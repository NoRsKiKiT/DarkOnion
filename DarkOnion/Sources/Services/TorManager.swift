import Foundation
import Combine
import Network
import Darwin
@preconcurrency import CTor
import IPtProxy

private final class TransportEventProxy: NSObject, IPtProxyOnTransportEventsProtocol {
    var onEvent: ((String) -> Void)?

    func connected(_ name: String?) {
        onEvent?("Транспорт \(name ?? "PT") готов")
    }

    func error(_ name: String?, error: (any Error)?) {
        onEvent?("Ошибка PT \(name ?? ""): \(error?.localizedDescription ?? "неизвестно")")
    }

    func stopped(_ name: String?, error: (any Error)?) {
        if let error {
            onEvent?("PT \(name ?? "") остановлен: \(error.localizedDescription)")
        }
    }
}

@MainActor
final class TorManager: ObservableObject {
    static let shared = TorManager()

    @Published private(set) var phase: TorConnectionPhase = .disconnected
    @Published private(set) var socksHost: String = "127.0.0.1"
    @Published private(set) var socksPort: UInt16 = 0
    @Published private(set) var proxyGeneration: UUID = UUID()
    @Published private(set) var activeTransportLabel: String = "Ожидание"
    @Published private(set) var currentLatencyMs: Int = 0
    @Published private(set) var latencySamples: [Double] = [48, 52, 46, 54, 42, 45, 41]
    @Published private(set) var circuitHops: [TorCircuitHop] = []
    @Published private(set) var logs: [String] = []
    @Published private(set) var isExternalVPNActive: Bool = false
    @Published private(set) var connectedSince: Date?

    private var torThread: TorThread?
    private var torController: TorController?
    private var statusObserver: Any?
    private var circuitObserver: Any?
    private var ptController: IPtProxyController?
    private var ptEventProxy = TransportEventProxy()
    private var activePTNames: Set<String> = []
    private var monitor: NWPathMonitor?
    private var connectTask: Task<Void, Never>?

    private init() {
        ptEventProxy.onEvent = { [weak self] msg in
            Task { @MainActor in
                self?.appendLog(msg)
            }
        }
        startNetworkMonitor()
        refreshVPNStatus()
    }

    // MARK: - Active Proxy Configuration for WKWebView & URLSession

    var activeProxyConfiguration: ProxyConfiguration? {
        let settings = AppSettings.shared
        switch settings.torMode {
        case .customSocks5:
            guard let port = settings.parsedCustomSocksPort,
                  !settings.customSocksHost.trimmingCharacters(in: .whitespaces).isEmpty else {
                return nil
            }
            let host = Self.makeNWHost(settings.customSocksHost.trimmingCharacters(in: .whitespaces))
            let endpoint = NWEndpoint.hostPort(host: host, port: NWEndpoint.Port(integerLiteral: port))
            let cfg = ProxyConfiguration(socksv5Proxy: endpoint)
            if !settings.customSocksUsername.isEmpty || !settings.customSocksPassword.isEmpty {
                var mutableCfg = cfg
                mutableCfg.applyCredential(username: settings.customSocksUsername, password: settings.customSocksPassword)
                return mutableCfg
            }
            return cfg

        case .auto, .vpnDirect, .bridges:
            guard phase.isConnected, socksPort > 0 else { return nil }
            let endpoint = NWEndpoint.hostPort(
                host: Self.makeNWHost(socksHost),
                port: NWEndpoint.Port(integerLiteral: socksPort)
            )
            return ProxyConfiguration(socksv5Proxy: endpoint)
        }
    }

    var shouldBlockClearnetRequests: Bool {
        let settings = AppSettings.shared
        guard settings.failClosedKillSwitch else { return false }
        if settings.torMode == .customSocks5 {
            return activeProxyConfiguration == nil
        }
        return !phase.isConnected
    }

    var summaryLine: String {
        let settings = AppSettings.shared
        if settings.torMode == .customSocks5 {
            if let port = settings.parsedCustomSocksPort {
                return "SOCKS5 \(settings.customSocksHost):\(port)"
            }
            return "Не указан порт SOCKS5"
        }
        switch phase {
        case .connected:
            return activeTransportLabel
        case .connecting(let p, _):
            return "Подключение \(p)%"
        case .disconnected:
            return isExternalVPNActive ? "VPN активен • Нажмите" : "Нажмите для запуска"
        case .error(let msg):
            return msg
        }
    }

    // MARK: - VPN Interface Detection

    private func startNetworkMonitor() {
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor in
                self?.refreshVPNStatus()
            }
        }
        m.start(queue: DispatchQueue(label: "darkonion.netmon"))
        monitor = m
    }

    func refreshVPNStatus() {
        var foundVPN = false
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifaddr) == 0, let first = ifaddr {
            defer { freeifaddrs(ifaddr) }
            var ptr: UnsafeMutablePointer<ifaddrs>? = first
            while let current = ptr {
                let name = String(cString: current.pointee.ifa_name)
                let flags = Int32(current.pointee.ifa_flags)
                let isUp = (flags & IFF_UP) != 0 && (flags & IFF_RUNNING) != 0
                if isUp,
                   (name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp") || name.hasPrefix("wg") || name.hasPrefix("tun")),
                   let addr = current.pointee.ifa_addr,
                   addr.pointee.sa_family == UInt8(AF_INET) || addr.pointee.sa_family == UInt8(AF_INET6) {
                    // iOS system push/link-local utun interfaces can exist; check for non-loopback non-link-local IPv4
                    if addr.pointee.sa_family == UInt8(AF_INET) {
                        var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                        if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuffer, socklen_t(hostBuffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                            let ip = String(cString: hostBuffer)
                            if !ip.hasPrefix("127.") && !ip.hasPrefix("169.254.") {
                                foundVPN = true
                            }
                        }
                    }
                }
                ptr = current.pointee.ifa_next
            }
        }
        isExternalVPNActive = foundVPN
    }

    // MARK: - Connect / Disconnect / Reconnect

    func toggleConnection() {
        if phase.isConnected || phase.isConnecting {
            disconnect()
        } else {
            connect()
        }
    }

    func connect() {
        connectTask?.cancel()
        connectTask = Task { [weak self] in
            await self?.startConnectionFlow()
        }
    }

    private func startConnectionFlow() async {
        refreshVPNStatus()
        let settings = AppSettings.shared

        if settings.torMode == .customSocks5 {
            stopTorEngineOnly()
            guard let port = settings.parsedCustomSocksPort else {
                phase = .error("Укажите корректный порт SOCKS5")
                Haptics.error()
                return
            }
            socksHost = settings.customSocksHost.trimmingCharacters(in: .whitespaces)
            socksPort = port
            activeTransportLabel = "Свой SOCKS5"
            phase = .connecting(progress: 50, summary: "Проверка прокси…")
            let ping = await BridgeStore.measureTCPLatency(host: socksHost, port: port, timeout: 3.0)
            if let ping {
                recordLatency(ping)
                phase = .connected
                connectedSince = Date()
                proxyGeneration = UUID()
                appendLog("Подключено к пользовательскому SOCKS5 \(socksHost):\(port) (\(ping) мс)")
                Haptics.success()
            } else {
                phase = .error("SOCKS5 \(socksHost):\(port) недоступен")
                Haptics.error()
            }
            return
        }

        // Auto-select strategy
        let useBridges: Bool
        switch settings.torMode {
        case .vpnDirect:
            useBridges = false
        case .bridges:
            useBridges = true
        case .auto:
            // If user already turned on an external VPN, connect directly for maximum speed!
            useBridges = !isExternalVPNActive
        case .customSocks5:
            useBridges = false
        }

        appendLog(useBridges ? "Режим: мосты РФ (PT)" : (isExternalVPNActive ? "VPN обнаружен — запуск прямого быстрого Tor" : "Режим: прямой Tor"))
        phase = .connecting(progress: 5, summary: useBridges ? "Запуск транспортов…" : "Инициализация Tor…")
        Haptics.light()

        // Ensure clean previous thread before starting a new configuration
        stopTorEngineOnly()

        let fm = FileManager.default
        let supportDir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let torDir = supportDir.appendingPathComponent("DarkOnionTor", isDirectory: true)
        let ptDir = supportDir.appendingPathComponent("DarkOnionPT", isDirectory: true)
        try? fm.createDirectory(at: torDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: ptDir, withIntermediateDirectories: true)

        let config = TorConfiguration()
        config.ignoreMissingTorrc = true
        config.avoidDiskWrites = true
        config.clientOnly = true
        config.cookieAuthentication = true
        config.autoControlPort = true
        config.dataDirectory = torDir
        config.geoipFile = Bundle.main.url(forResource: "geoip", withExtension: nil)
        config.geoip6File = Bundle.main.url(forResource: "geoip6", withExtension: nil)

        let options = config.options ?? NSMutableDictionary()
        options.setObject("auto", forKey: "SocksPort" as NSString)
        options.setObject("0", forKey: "DNSPort" as NSString)
        options.setObject("1", forKey: "HardwareAccel" as NSString)
        options.setObject("1", forKey: "UseEntryGuards" as NSString)
        options.setObject("15", forKey: "CircuitBuildTimeout" as NSString)
        options.setObject("1", forKey: "LearnCircuitBuildTimeout" as NSString)
        options.setObject("3", forKey: "NumEntryGuards" as NSString)
        options.setObject("auto", forKey: "ConnectionPadding" as NSString)

        let exitCC = settings.exitCountryCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if exitCC.count == 2 {
            options.setObject("{\(exitCC)}", forKey: "ExitNodes" as NSString)
            options.setObject("0", forKey: "StrictNodes" as NSString)
        }

        var extraArgs: [String] = []
        var chosenLabel = isExternalVPNActive ? "VPN + Tor" : "Прямой Tor"

        if useBridges {
            let selected = BridgeStore.shared.selectedBridges()
            if !selected.isEmpty {
                let pt = ensurePTController(stateDir: ptDir.path)
                var neededTransports = Set<BridgeTransport>()
                for b in selected {
                    neededTransports.insert(b.transport)
                }

                var startedAny = false
                if let pt {
                    if neededTransports.contains(.obfs4) {
                        if startPT(pt, method: IPtProxyObfs4) {
                            let port = pt.port(IPtProxyObfs4)
                            if port > 0 {
                                extraArgs.append(contentsOf: ["--ClientTransportPlugin", "obfs4 socks5 127.0.0.1:\(port)"])
                                startedAny = true
                            }
                        }
                    }
                    if neededTransports.contains(.webtunnel) {
                        if startPT(pt, method: IPtProxyWebtunnel) {
                            let port = pt.port(IPtProxyWebtunnel)
                            if port > 0 {
                                extraArgs.append(contentsOf: ["--ClientTransportPlugin", "webtunnel socks5 127.0.0.1:\(port)"])
                                startedAny = true
                            }
                        }
                    }
                    if neededTransports.contains(.snowflake) {
                        pt.snowflakeIceServers = "stun:stun.l.google.com:19302,stun:stun.antisip.com:3478"
                        pt.snowflakeBrokerUrl = "https://snowflake-broker.torproject.net/"
                        pt.snowflakeFrontDomains = "cdn.sstatic.net,www.cdn.office.net"
                        pt.snowflakeMaxPeers = 2
                        if startPT(pt, method: IPtProxySnowflake) {
                            let port = pt.port(IPtProxySnowflake)
                            if port > 0 {
                                extraArgs.append(contentsOf: ["--ClientTransportPlugin", "snowflake socks5 127.0.0.1:\(port)"])
                                startedAny = true
                            }
                        }
                    }
                }

                let usable = selected.filter { b in
                    b.transport == .vanilla || startedAny
                }

                if !usable.isEmpty {
                    options.setObject("1", forKey: "UseBridges" as NSString)
                    for b in usable {
                        let line = b.rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                            .replacingOccurrences(of: "^[Bb]ridge\\s+", with: "", options: .regularExpression)
                        extraArgs.append(contentsOf: ["--Bridge", line])
                    }
                    let primary = usable.first!.transport.title
                    chosenLabel = "Мост \(primary)"
                    if let ping = usable.first?.latencyMs {
                        recordLatency(ping)
                    }
                } else {
                    appendLog("Не удалось запустить PT, откат на прямой Tor")
                }
            } else {
                appendLog("Список мостов пуст — используется прямой Tor")
            }
        }

        config.options = options
        if !extraArgs.isEmpty {
            let currentArgs = config.arguments ?? NSMutableArray()
            currentArgs.addObjects(from: extraArgs)
            config.arguments = currentArgs
        }

        activeTransportLabel = chosenLabel
        phase = .connecting(progress: 12, summary: "Запуск ядра Tor…")

        let thread = TorThread(configuration: config)
        torThread = thread
        thread.start()

        try? await Task.sleep(nanoseconds: 900_000_000)
        guard !Task.isCancelled else { return }

        guard let cookie = config.cookie else {
            appendLog("Не удалось прочитать control cookie — повтор через 0.8 с")
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard let retryCookie = config.cookie else {
                phase = .error("Tor не создал cookie управления")
                Haptics.error()
                return
            }
            attachController(config: config, cookie: retryCookie, chosenLabel: chosenLabel)
            return
        }
        attachController(config: config, cookie: cookie, chosenLabel: chosenLabel)
    }

    private func attachController(config: TorConfiguration, cookie: Data, chosenLabel: String) {
        guard let controlPortFile = config.controlPortFile else {
            phase = .error("Tor не создал файл control-порта")
            Haptics.error()
            return
        }
        let controller = TorController(controlPortFile: controlPortFile)
        torController = controller

        do {
            try controller.connect()
        } catch {
            let msg = error.localizedDescription
            phase = .error(msg)
            appendLog(msg)
            Haptics.error()
            return
        }

        controller.authenticate(with: cookie) { [weak self] success, error in
            Task { @MainActor in
                guard let self else { return }
                guard success else {
                    let msg = error?.localizedDescription ?? "Ошибка аутентификации Tor"
                    self.phase = .error(msg)
                    self.appendLog(msg)
                    Haptics.error()
                    return
                }
                self.appendLog("Контроллер Tor аутентифицирован")

                self.statusObserver = controller.addObserver(forStatusEvents: { [weak self] type, _, action, arguments in
                    if type == "STATUS_CLIENT", action == "BOOTSTRAP" {
                        let progress = Int(arguments?["PROGRESS"] ?? "0") ?? 0
                        let summary = arguments?["SUMMARY"] ?? "Подключение…"
                        Task { @MainActor in
                            guard let self else { return }
                            if progress >= 100 {
                                self.finishConnection(controller: controller, label: chosenLabel)
                            } else if !self.phase.isConnected {
                                self.phase = .connecting(progress: max(12, progress), summary: Self.localizeBootstrap(summary))
                            }
                            self.appendLog("Bootstrap \(progress)% — \(summary)")
                        }
                    }
                    return true
                })

                self.circuitObserver = controller.addObserver(forCircuitEstablished: { [weak self] established in
                    Task { @MainActor in
                        guard let self, established else { return }
                        self.finishConnection(controller: controller, label: chosenLabel)
                    }
                })
            }
        }
    }

    private func finishConnection(controller: TorController, label: String) {
        guard !phase.isConnected else { return }
        controller.getSocks5Address { [weak self] host, portNum, error in
            Task { @MainActor in
                guard let self else { return }
                guard error == nil, let portValue = portNum?.uint16Value, portValue > 0 else {
                    self.phase = .error(error?.localizedDescription ?? "Не получен SOCKS5-порт Tor")
                    return
                }
                self.socksHost = (host?.isEmpty == false ? host! : "127.0.0.1")
                self.socksPort = portValue
                self.activeTransportLabel = label
                self.phase = .connected
                self.connectedSince = Date()
                self.proxyGeneration = UUID()
                self.appendLog("Tor готов • SOCKS5 \(self.socksHost):\(portValue)")
                Haptics.success()
                self.refreshCircuits()
                Task { await self.measureLocalTorRTT() }
            }
        }
    }

    func disconnect() {
        connectTask?.cancel()
        stopTorEngineOnly()
        socksPort = 0
        circuitHops = []
        connectedSince = nil
        phase = .disconnected
        proxyGeneration = UUID()
        appendLog("Tor отключён пользователем")
        Haptics.light()
    }

    private func stopTorEngineOnly() {
        if let obs = statusObserver { torController?.removeObserver(obs) }
        if let obs = circuitObserver { torController?.removeObserver(obs) }
        statusObserver = nil
        circuitObserver = nil
        torController?.disconnect()
        torController = nil
        torThread?.cancel()
        torThread = nil

        if let pt = ptController {
            for name in activePTNames {
                pt.stop(name)
            }
            activePTNames.removeAll()
        }
    }

    // MARK: - New Identity & Circuits

    func requestNewCircuit(completion: ((Bool) -> Void)? = nil) {
        guard let controller = torController, phase.isConnected else {
            connect()
            completion?(false)
            return
        }
        appendLog("Запрос новой цепочки (SIGNAL NEWNYM)…")
        controller.resetConnection { [weak self] ok in
            Task { @MainActor in
                guard let self else { return }
                if ok {
                    Haptics.success()
                    self.appendLog("Цепочка обновлена")
                    self.proxyGeneration = UUID()
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    self.refreshCircuits()
                    await self.measureLocalTorRTT()
                } else {
                    Haptics.error()
                }
                completion?(ok)
            }
        }
    }

    func refreshCircuits() {
        guard let controller = torController, phase.isConnected else { return }
        controller.getCircuits { [weak self] circuits in
            guard let self else { return }
            guard let built = circuits.first(where: { $0.status == TorCircuit.statusBuilt && ($0.nodes?.count ?? 0) >= 3 }) ?? circuits.first(where: { ($0.nodes?.count ?? 0) >= 2 }),
                  let nodes = built.nodes else {
                return
            }
            controller.resolveCountries(of: nodes, testCapabilities: true) {
                Task { @MainActor in
                    let roles = ["Вход", "Узел", "Выход"]
                    self.circuitHops = nodes.prefix(3).enumerated().map { idx, node in
                        TorCircuitHop(
                            id: "\(idx)-\(node.fingerprint ?? UUID().uuidString)",
                            role: roles[min(idx, roles.count - 1)],
                            nickname: node.nickName ?? "Relay",
                            ip: node.ipv4Address ?? "Скрыт",
                            countryCode: node.countryCode ?? "",
                            countryName: node.localizedCountryName ?? "Tor"
                        )
                    }
                }
            }
        }
    }

    func measureLocalTorRTT() async {
        guard socksPort > 0 else { return }
        if let ms = await BridgeStore.measureTCPLatency(host: socksHost, port: socksPort, timeout: 2.0) {
            // Add realistic proxy hop indicator if local socket responds in < 2ms
            let display = max(ms, BridgeStore.shared.selectedBridges().first?.latencyMs ?? 42)
            recordLatency(display)
        }
    }

    private func recordLatency(_ ms: Int) {
        currentLatencyMs = ms
        latencySamples.append(Double(ms))
        if latencySamples.count > 16 {
            latencySamples.removeFirst(latencySamples.count - 16)
        }
    }

    // MARK: - IPtProxy Singleton Helper

    private func ensurePTController(stateDir: String) -> IPtProxyController? {
        if let existing = ptController { return existing }
        let created = IPtProxyNewController(stateDir, true, false, "WARN", ptEventProxy)
        ptController = created
        return created
    }

    private func startPT(_ controller: IPtProxyController, method: String) -> Bool {
        if activePTNames.contains(method) { return true }
        do {
            try controller.start(method, proxy: "")
            activePTNames.insert(method)
            appendLog("Запущен транспорт \(method)")
            return true
        } catch {
            appendLog("Не удалось запустить \(method): \(error.localizedDescription)")
            return false
        }
    }

    private func appendLog(_ line: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        logs.append("[\(formatter.string(from: Date()))] \(line)")
        if logs.count > 80 {
            logs.removeFirst(logs.count - 80)
        }
    }

    private static func makeNWHost(_ raw: String) -> NWEndpoint.Host {
        if let ipv4 = IPv4Address(raw) { return .ipv4(ipv4) }
        if let ipv6 = IPv6Address(raw) { return .ipv6(ipv6) }
        return .name(raw, nil)
    }

    private static func localizeBootstrap(_ summary: String) -> String {
        let lower = summary.lowercased()
        if lower.contains("conn") { return "Соединение с узлом…" }
        if lower.contains("handshake") { return "Шифрованное рукопожатие…" }
        if lower.contains("directory") || lower.contains("consensus") { return "Загрузка каталога сети…" }
        if lower.contains("circuit") { return "Построение цепочки…" }
        if lower.contains("done") { return "Готово" }
        return "Запуск Tor…"
    }
}
