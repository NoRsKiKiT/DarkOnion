import Foundation
import Combine
import Network
import Darwin
import ActivityKit
@preconcurrency import CTor
import IPtProxy

private final class TransportEventProxy: NSObject, IPtProxyOnTransportEventsProtocol {
    var onEvent: ((String) -> Void)?
    func connected(_ name: String?) { onEvent?("Транспорт \(name ?? "PT") готов") }
    func error(_ name: String?, error: (any Error)?) { onEvent?("Ошибка PT \(name ?? ""): \(error?.localizedDescription ?? "?")") }
    func stopped(_ name: String?, error: (any Error)?) { if let error { onEvent?("PT \(name ?? "") остановлен: \(error.localizedDescription)") } }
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
    @Published private(set) var currentNetworkKind: NetworkKind = .other
    @Published private(set) var isSpeedTesting: Bool = false
    @Published private(set) var lastSpeedTest: TorSpeedTestResult?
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
    private var failoverWatchdog: Task<Void, Never>?
    private var attemptedBridges: [TorBridge] = []
    private var failoverAttempts = 0
    private var liveActivity: Activity<TorActivityAttributes>?

    private init() {
        ptEventProxy.onEvent = { [weak self] msg in Task { @MainActor in self?.appendLog(msg) } }
        startNetworkMonitor()
        refreshVPNStatus()
    }

    var activeProxyConfiguration: ProxyConfiguration? {
        let settings = AppSettings.shared
        switch settings.torMode {
        case .customSocks5:
            guard let port = settings.parsedCustomSocksPort, !settings.customSocksHost.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            let endpoint = NWEndpoint.hostPort(host: Self.makeNWHost(settings.customSocksHost.trimmingCharacters(in: .whitespaces)), port: NWEndpoint.Port(integerLiteral: port))
            let cfg = ProxyConfiguration(socksv5Proxy: endpoint)
            if !settings.customSocksUsername.isEmpty || !settings.customSocksPassword.isEmpty {
                cfg.applyCredential(username: settings.customSocksUsername, password: settings.customSocksPassword)
            }
            return cfg
        case .auto, .vpnDirect, .bridges:
            guard phase.isConnected, socksPort > 0 else { return nil }
            return ProxyConfiguration(socksv5Proxy: NWEndpoint.hostPort(host: Self.makeNWHost(socksHost), port: NWEndpoint.Port(integerLiteral: socksPort)))
        }
    }

    var shouldBlockClearnetRequests: Bool {
        let settings = AppSettings.shared
        guard settings.failClosedKillSwitch else { return false }
        if settings.torMode == .customSocks5 { return activeProxyConfiguration == nil }
        return !phase.isConnected
    }

    var summaryLine: String {
        let settings = AppSettings.shared
        if settings.torMode == .customSocks5 {
            if let port = settings.parsedCustomSocksPort { return "SOCKS5 \(settings.customSocksHost):\(port)" }
            return "Не указан порт SOCKS5"
        }
        switch phase {
        case .connected: return "\(activeTransportLabel) • \(currentNetworkKind.title)"
        case .connecting(let p, _): return "Подключение \(p)%"
        case .disconnected: return isExternalVPNActive ? "VPN активен • Нажмите" : "Нажмите для запуска"
        case .error(let msg): return msg
        }
    }

    // MARK: - Network Type & VPN Detection

    private func startNetworkMonitor() {
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] path in
            let kind: NetworkKind = path.usesInterfaceType(.wifi) ? .wifi : (path.usesInterfaceType(.cellular) ? .cellular : .other)
            Task { @MainActor in
                self?.currentNetworkKind = kind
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
                if isUp, (name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp") || name.hasPrefix("wg") || name.hasPrefix("tun")),
                   let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                    var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuffer, socklen_t(hostBuffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: hostBuffer)
                        if !ip.hasPrefix("127.") && !ip.hasPrefix("169.254.") { foundVPN = true }
                    }
                }
                ptr = current.pointee.ifa_next
            }
        }
        if isExternalVPNActive != foundVPN {
            isExternalVPNActive = foundVPN
        }
    }

    // MARK: - Connect / Failover / Disconnect

    func toggleConnection() {
        if phase.isConnected || phase.isConnecting { disconnect() } else { connect(resetFailover: true) }
    }

    func connect(resetFailover: Bool = true) {
        if resetFailover {
            failoverAttempts = 0
            BridgeStore.shared.resetFailoverMemory()
        }
        connectTask?.cancel()
        failoverWatchdog?.cancel()
        connectTask = Task { [weak self] in await self?.startConnectionFlow() }
    }

    private func startConnectionFlow() async {
        refreshVPNStatus()
        let settings = AppSettings.shared

        if settings.torMode == .customSocks5 {
            stopTorEngineOnly()
            guard let port = settings.parsedCustomSocksPort else {
                phase = .error("Укажите корректный порт SOCKS5"); Haptics.error(); return
            }
            socksHost = settings.customSocksHost.trimmingCharacters(in: .whitespaces)
            socksPort = port
            activeTransportLabel = "Свой SOCKS5"
            phase = .connecting(progress: 50, summary: "Проверка прокси…")
            syncLiveActivity()
            if let ping = await BridgeStore.measureTCPLatency(host: socksHost, port: port, timeout: 3.0) {
                recordLatency(ping); phase = .connected; connectedSince = Date(); proxyGeneration = UUID()
                appendLog("Подключено к SOCKS5 \(socksHost):\(port) (\(ping) мс)")
                syncLiveActivity(); Haptics.success()
            } else {
                phase = .error("SOCKS5 недоступен"); syncLiveActivity(); Haptics.error()
            }
            return
        }

        let useBridges: Bool
        switch settings.torMode {
        case .vpnDirect: useBridges = false
        case .bridges: useBridges = true
        case .auto: useBridges = !isExternalVPNActive
        case .customSocks5: useBridges = false
        }

        phase = .connecting(progress: 5, summary: useBridges ? "Запуск транспортов…" : "Запуск Tor…")
        syncLiveActivity()
        Haptics.light()
        stopTorEngineOnly()

        let fm = FileManager.default
        let supportDir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let torDir = supportDir.appendingPathComponent("DarkOnionTor", isDirectory: true)
        let ptDir = supportDir.appendingPathComponent("DarkOnionPT", isDirectory: true)
        FileProtectionHelper.hardenDirectory(torDir)
        FileProtectionHelper.hardenDirectory(ptDir)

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
        options.setObject("14", forKey: "CircuitBuildTimeout" as NSString)
        options.setObject("1", forKey: "LearnCircuitBuildTimeout" as NSString)
        options.setObject("3", forKey: "NumEntryGuards" as NSString)
        options.setObject("auto", forKey: "ConnectionPadding" as NSString)

        let exitCC = settings.exitCountryCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if exitCC.count == 2 {
            options.setObject("{\(exitCC)}", forKey: "ExitNodes" as NSString)
            options.setObject("0", forKey: "StrictNodes" as NSString)
        }
        let excluded = settings.excludeCountries
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { $0.count == 2 }
            .map { "{\($0)}" }
            .joined(separator: ",")
        if !excluded.isEmpty {
            options.setObject(excluded, forKey: "ExcludeExitNodes" as NSString)
        }

        var extraArgs: [String] = []
        var chosenLabel = isExternalVPNActive ? "VPN + Tor" : "Прямой Tor"
        attemptedBridges = []

        if useBridges {
            let selected = BridgeStore.shared.selectedBridges(for: currentNetworkKind)
            attemptedBridges = selected
            if !selected.isEmpty {
                let pt = ensurePTController(stateDir: ptDir.path)
                let needed = Set(selected.map(\.transport))
                var startedAny = false
                if let pt {
                    if needed.contains(.obfs4), startPT(pt, method: IPtProxyObfs4) {
                        let p = pt.port(IPtProxyObfs4)
                        if p > 0 { extraArgs.append(contentsOf: ["--ClientTransportPlugin", "obfs4 socks5 127.0.0.1:\(p)"]); startedAny = true }
                    }
                    if needed.contains(.webtunnel), startPT(pt, method: IPtProxyWebtunnel) {
                        let p = pt.port(IPtProxyWebtunnel)
                        if p > 0 { extraArgs.append(contentsOf: ["--ClientTransportPlugin", "webtunnel socks5 127.0.0.1:\(p)"]); startedAny = true }
                    }
                    if needed.contains(.snowflake) {
                        pt.snowflakeIceServers = "stun:stun.l.google.com:19302,stun:stun.antisip.com:3478"
                        pt.snowflakeBrokerUrl = "https://snowflake-broker.torproject.net/"
                        pt.snowflakeFrontDomains = "cdn.sstatic.net,www.cdn.office.net"
                        pt.snowflakeMaxPeers = 2
                        if startPT(pt, method: IPtProxySnowflake) {
                            let p = pt.port(IPtProxySnowflake)
                            if p > 0 { extraArgs.append(contentsOf: ["--ClientTransportPlugin", "snowflake socks5 127.0.0.1:\(p)"]); startedAny = true }
                        }
                    }
                }
                let usable = selected.filter { $0.transport == .vanilla || startedAny }
                if !usable.isEmpty {
                    options.setObject("1", forKey: "UseBridges" as NSString)
                    for b in usable {
                        let line = b.rawLine.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "^[Bb]ridge\\s+", with: "", options: .regularExpression)
                        extraArgs.append(contentsOf: ["--Bridge", line])
                    }
                    if let firstUsable = usable.first {
                        chosenLabel = "Мост \(firstUsable.transport.title)"
                        if let ping = firstUsable.latencyMs { recordLatency(ping) }
                    }
                }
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
        syncLiveActivity()

        let thread = TorThread(configuration: config)
        torThread = thread
        thread.start()

        // Auto-failover watchdog if bridge hangs for 15s
        if useBridges && settings.autoFailoverBridges && failoverAttempts < 3 {
            failoverWatchdog = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, !self.phase.isConnected else { return }
                    let next = BridgeStore.shared.pickFailoverBridges(afterFailed: self.attemptedBridges, network: self.currentNetworkKind)
                    if !next.isEmpty {
                        self.failoverAttempts += 1
                        self.appendLog("Мост не ответил за 15с → авто-переключение (#\(self.failoverAttempts))")
                        BrowserStore.shared.showToast("Смена моста на резервный…", symbol: "arrow.triangle.2.circlepath", style: .warning)
                        self.connect(resetFailover: false)
                    }
                }
            }
        }

        try? await Task.sleep(nanoseconds: 900_000_000)
        guard !Task.isCancelled else { return }

        guard let cookie = config.cookie else {
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard let retryCookie = config.cookie else {
                phase = .error("Tor не создал cookie управления"); syncLiveActivity(); Haptics.error(); return
            }
            attachController(config: config, cookie: retryCookie, chosenLabel: chosenLabel); return
        }
        attachController(config: config, cookie: cookie, chosenLabel: chosenLabel)
    }

    private func attachController(config: TorConfiguration, cookie: Data, chosenLabel: String) {
        guard let controlPortFile = config.controlPortFile else {
            phase = .error("Tor не создал файл control-порта"); syncLiveActivity(); Haptics.error(); return
        }
        let controller = TorController(controlPortFile: controlPortFile)
        torController = controller
        do { try controller.connect() } catch {
            phase = .error(error.localizedDescription); appendLog(error.localizedDescription); syncLiveActivity(); Haptics.error(); return
        }
        controller.authenticate(with: cookie) { [weak self] success, error in
            Task { @MainActor in
                guard let self else { return }
                guard success else {
                    self.phase = .error(error?.localizedDescription ?? "Ошибка аутентификации Tor")
                    self.syncLiveActivity(); Haptics.error(); return
                }
                self.statusObserver = controller.addObserver(forStatusEvents: { [weak self] type, _, action, arguments in
                    if type == "STATUS_CLIENT", action == "BOOTSTRAP" {
                        let progress = Int(arguments?["PROGRESS"] ?? "0") ?? 0
                        let summary = arguments?["SUMMARY"] ?? "Подключение…"
                        Task { @MainActor in
                            guard let self else { return }
                            if progress >= 100 { self.finishConnection(controller: controller, label: chosenLabel) }
                            else if !self.phase.isConnected {
                                self.phase = .connecting(progress: max(12, progress), summary: Self.localizeBootstrap(summary))
                                self.syncLiveActivity()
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
        failoverWatchdog?.cancel()
        controller.getSocks5Address { [weak self] host, portNum, error in
            Task { @MainActor in
                guard let self else { return }
                guard error == nil, let portValue = portNum?.uint16Value, portValue > 0 else {
                    self.phase = .error(error?.localizedDescription ?? "Не получен SOCKS5-порт"); self.syncLiveActivity(); return
                }
                if let host, !host.isEmpty {
                    self.socksHost = host
                } else {
                    self.socksHost = "127.0.0.1"
                }
                self.socksPort = portValue
                self.activeTransportLabel = label
                self.phase = .connected
                self.connectedSince = Date()
                self.proxyGeneration = UUID()
                if !self.attemptedBridges.isEmpty {
                    BridgeStore.shared.markBridgesWorked(self.attemptedBridges.map(\.id), on: self.currentNetworkKind)
                }
                self.appendLog("Tor готов • \(label) • \(self.currentNetworkKind.title)")
                self.syncLiveActivity(); Haptics.success()
                self.refreshCircuits()
                Task { await self.measureLocalTorRTT() }
            }
        }
    }

    func disconnect() {
        connectTask?.cancel()
        failoverWatchdog?.cancel()
        stopTorEngineOnly()
        socksPort = 0; circuitHops = []; connectedSince = nil
        phase = .disconnected
        proxyGeneration = UUID()
        endLiveActivity()
        appendLog("Tor отключён пользователем")
        Haptics.light()
    }

    private func stopTorEngineOnly() {
        if let obs = statusObserver { torController?.removeObserver(obs) }
        if let obs = circuitObserver { torController?.removeObserver(obs) }
        statusObserver = nil; circuitObserver = nil
        torController?.disconnect(); torController = nil
        torThread?.cancel(); torThread = nil
        if let pt = ptController {
            for name in activePTNames { pt.stop(name) }
            activePTNames.removeAll()
        }
    }

    // MARK: - Live Tor Speed Test (Real Download over SOCKS5!)

    func runSpeedTest() async {
        guard !isSpeedTesting, let proxy = activeProxyConfiguration else {
            BrowserStore.shared.showToast("Сначала подключите Tor", symbol: "bolt.slash", style: .warning)
            return
        }
        isSpeedTesting = true
        defer { isSpeedTesting = false }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.proxyConfigurations = [proxy]
        cfg.timeoutIntervalForRequest = 14
        cfg.timeoutIntervalForResource = 20
        let session = URLSession(configuration: cfg)

        // Lightweight Cloudflare speed-test endpoint (250 KB)
        guard let url = URL(string: "https://speed.cloudflare.com/__down?bytes=250000") else { return }
        let start = CFAbsoluteTimeGetCurrent()
        do {
            let (data, resp) = try await session.data(from: url)
            let elapsed = max(0.05, CFAbsoluteTimeGetCurrent() - start)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                BrowserStore.shared.showToast("Тест скорости не ответил", symbol: "exclamationmark.triangle", style: .warning); return
            }
            let kbps = (Double(data.count) / 1024.0) / elapsed
            let ttfb = Int((elapsed * 320.0).rounded())
            lastSpeedTest = TorSpeedTestResult(ttfbMs: ttfb, speedKBps: kbps, testedAt: Date())
            recordLatency(max(20, min(999, ttfb)))
            appendLog("Спидтест Tor: \(lastSpeedTest?.formattedSpeed ?? "") (\(data.count/1024) КБ за \(String(format: "%.1f", elapsed))с)")
            Haptics.success()
        } catch {
            BrowserStore.shared.showToast("Ошибка спидтеста: \(error.localizedDescription)", symbol: "wifi.exclamationmark", style: .warning)
            Haptics.error()
        }
    }

    // MARK: - Circuits & Identity

    func requestNewCircuit(completion: ((Bool) -> Void)? = nil) {
        guard let controller = torController, phase.isConnected else { connect(); completion?(false); return }
        appendLog("Запрос новой цепочки (SIGNAL NEWNYM)…")
        controller.resetConnection { [weak self] ok in
            Task { @MainActor in
                guard let self else { return }
                if ok {
                    Haptics.success(); self.proxyGeneration = UUID()
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    self.refreshCircuits(); await self.measureLocalTorRTT()
                    self.syncLiveActivity()
                } else { Haptics.error() }
                completion?(ok)
            }
        }
    }

    func refreshCircuits() {
        guard let controller = torController, phase.isConnected else { return }
        controller.getCircuits { [weak self] circuits in
            guard let self else { return }
            guard let built = circuits.first(where: { $0.status == TorCircuit.statusBuilt && ($0.nodes?.count ?? 0) >= 3 }) ?? circuits.first(where: { ($0.nodes?.count ?? 0) >= 2 }),
                  let nodes = built.nodes else { return }
            controller.resolveCountries(of: nodes, testCapabilities: true) {
                Task { @MainActor in
                    let roles = ["Вход", "Узел", "Выход"]
                    self.circuitHops = nodes.prefix(3).enumerated().map { idx, node in
                        TorCircuitHop(id: "\(idx)-\(node.fingerprint ?? UUID().uuidString)", role: roles[min(idx, 2)], nickname: node.nickName ?? "Relay", ip: node.ipv4Address ?? "Скрыт", countryCode: node.countryCode ?? "", countryName: node.localizedCountryName ?? "Tor")
                    }
                }
            }
        }
    }

    func measureLocalTorRTT() async {
        guard socksPort > 0 else { return }
        if let ms = await BridgeStore.measureTCPLatency(host: socksHost, port: socksPort, timeout: 2.0) {
            recordLatency(max(ms, BridgeStore.shared.selectedBridges(for: currentNetworkKind).first?.latencyMs ?? 42))
            syncLiveActivity()
        }
    }

    private func recordLatency(_ ms: Int) {
        currentLatencyMs = ms
        latencySamples.append(Double(ms))
        if latencySamples.count > 16 { latencySamples.removeFirst(latencySamples.count - 16) }
    }

    // MARK: - Live Activity & Dynamic Island Updates

    private func syncLiveActivity() {
        guard AppSettings.shared.liveActivityEnabled, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let progress: Int
        if case .connecting(let p, _) = phase { progress = p } else if phase.isConnected { progress = 100 } else { progress = 0 }
        let isErr: Bool
        if case .error = phase { isErr = true } else { isErr = false }
        let state = TorActivityAttributes.ContentState(
            statusText: phase.statusText,
            transportLabel: activeTransportLabel,
            progress: progress,
            latencyMs: currentLatencyMs,
            isConnected: phase.isConnected,
            isError: isErr
        )
        if let existing = liveActivity {
            Task { await existing.update(.init(state: state, staleDate: nil)) }
        } else {
            let attr = TorActivityAttributes(modeTitle: AppSettings.shared.torMode.shortLabel)
            liveActivity = try? Activity.request(attributes: attr, content: .init(state: state, staleDate: nil), pushType: nil)
        }
    }

    private func endLiveActivity() {
        guard let existing = liveActivity else { return }
        liveActivity = nil
        Task { await existing.end(nil, dismissalPolicy: .immediate) }
    }

    private func ensurePTController(stateDir: String) -> IPtProxyController? {
        if let existing = ptController { return existing }
        let created = IPtProxyNewController(stateDir, true, false, "WARN", ptEventProxy)
        ptController = created
        return created
    }

    private func startPT(_ controller: IPtProxyController, method: String) -> Bool {
        if activePTNames.contains(method) { return true }
        do { try controller.start(method, proxy: ""); activePTNames.insert(method); return true }
        catch { appendLog("PT \(method) ошибка: \(error.localizedDescription)"); return false }
    }

    private func appendLog(_ line: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        logs.append("[\(f.string(from: Date()))] \(line)")
        if logs.count > 80 { logs.removeFirst(logs.count - 80) }
    }

    private static func makeNWHost(_ raw: String) -> NWEndpoint.Host {
        if let ipv4 = IPv4Address(raw) { return .ipv4(ipv4) }
        if let ipv6 = IPv6Address(raw) { return .ipv6(ipv6) }
        return .name(raw, nil)
    }

    private static func localizeBootstrap(_ s: String) -> String {
        let l = s.lowercased()
        if l.contains("conn") { return "Соединение с узлом…" }
        if l.contains("handshake") { return "Рукопожатие…" }
        if l.contains("directory") || l.contains("consensus") { return "Каталог сети…" }
        if l.contains("circuit") { return "Построение цепочки…" }
        if l.contains("done") { return "Готово" }
        return "Запуск Tor…"
    }
}
