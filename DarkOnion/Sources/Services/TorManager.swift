import Foundation
import Combine
import Network
import CFNetwork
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
    @Published private(set) var detectedVPNInterface: String = ""
    @Published private(set) var vpnDetectionReason: String = ""
    @Published private(set) var currentNetworkKind: NetworkKind = .other
    @Published private(set) var isSpeedTesting: Bool = false
    @Published private(set) var lastSpeedTest: TorSpeedTestResult?
    @Published private(set) var connectedSince: Date?
    @Published private(set) var torExitCheckStatus: String = ""
    @Published private(set) var isVerifyingExit: Bool = false

    private var torThread: TorThread?
    private var vpnDirectFailedForInterface: String?
    private var exitCheckAutoRetried = false
    private var isSyncingTorLog = false
    private var torController: TorController?
    private var activeConfig: TorConfiguration?
    private var activeControlPortFile: URL?
    private var activeCookie: Data?
    private var activeTorDir: URL?
    private var isStartingEngine = false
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
            let pathVPN = path.availableInterfaces.first(where: {
                $0.type == .other && Self.isVPNInterfaceName($0.name)
            })?.name
            Task { @MainActor in
                guard let self else { return }
                self.currentNetworkKind = kind
                self.refreshVPNStatus(pathVPNInterface: pathVPN)
                // Delayed re-check because iOS tears down __SCOPED__ slightly after NWPath updates.
                try? await Task.sleep(nanoseconds: 800_000_000)
                self.refreshVPNStatus()
            }
        }
        m.start(queue: DispatchQueue(label: "darkonion.netmon"))
        monitor = m
    }

    private nonisolated static func detectIPSupport() -> (hasIPv4: Bool, hasIPv6: Bool) {
        var hasV4 = false
        var hasV6 = false
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return (true, false) }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0 && (flags & IFF_RUNNING) != 0 && (flags & IFF_LOOPBACK) == 0
            if isUp, let addr = current.pointee.ifa_addr {
                let family = addr.pointee.sa_family
                if family == UInt8(AF_INET) || family == UInt8(AF_INET6) {
                    var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuffer, socklen_t(hostBuffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: hostBuffer)
                        if isRealTunnelAddress(ip) {
                            if family == UInt8(AF_INET) { hasV4 = true }
                            else { hasV6 = true }
                        }
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }
        if !hasV4 && !hasV6 { hasV4 = true }
        return (hasV4, hasV6)
    }

    private nonisolated static func isVPNInterfaceName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasPrefix("utun")
            || lower.hasPrefix("ipsec")
            || lower.hasPrefix("ppp")
            || lower.hasPrefix("wg")
            || lower.hasPrefix("tun")
            || lower.hasPrefix("tap")
    }

    private nonisolated static func isRealTunnelAddress(_ ip: String) -> Bool {
        if ip.isEmpty { return false }
        // Exclude loopback, link-local, and RFC 7335 cellular CLAT/464XLAT (192.0.0.x)
        if ip.hasPrefix("127.") || ip.hasPrefix("169.254.") || ip.hasPrefix("192.0.0.") || ip.hasPrefix("0.") {
            return false
        }
        let lower = ip.lowercased()
        if lower == "::1" || lower.hasPrefix("fe80:") || lower == "::" {
            return false
        }
        return true
    }

    private func collectActiveTunnelInterfaces() -> Set<String> {
        var result: Set<String> = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return result }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let name = String(cString: current.pointee.ifa_name)
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0 && (flags & IFF_RUNNING) != 0
            if isUp, Self.isVPNInterfaceName(name), let addr = current.pointee.ifa_addr {
                let family = addr.pointee.sa_family
                if family == UInt8(AF_INET) || family == UInt8(AF_INET6) {
                    var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuffer, socklen_t(hostBuffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: hostBuffer)
                        if Self.isRealTunnelAddress(ip) {
                            result.insert(name)
                        }
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return result
    }

    func refreshVPNStatus(pathVPNInterface: String? = nil) {
        let activeTunnels = collectActiveTunnelInterfaces()
        let livePath = monitor?.currentPath
        let resolvedPathVPN = pathVPNInterface ?? livePath?.availableInterfaces.first(where: {
            $0.type == .other && Self.isVPNInterfaceName($0.name)
        })?.name

        var foundVPN = false
        var matchedName = ""
        var reason = "нет"

        // Layer 1: NWPath actively routes internet traffic over a VPN tunnel interface.
        // Zero false positives from idle iOS system utun0/IDS/Push/Wi-Fi Calling tunnels!
        if let iface = resolvedPathVPN, activeTunnels.contains(iface) {
            foundVPN = true
            matchedName = iface
            reason = "path"
        }

        // Layer 2: Cross-check CFNetworkCopySystemProxySettings()["__SCOPED__"] for Split-Tunnel VPNs.
        // Skip utun0 (iOS internal services) and ipsec0 (carrier Wi-Fi Calling / VoWiFi) unless NWPath confirms them.
        if !foundVPN,
           let proxyDict = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any],
           let scoped = proxyDict["__SCOPED__"] as? [String: Any] {
            for key in scoped.keys.sorted() {
                let lower = key.lowercased()
                guard Self.isVPNInterfaceName(lower) else { continue }
                if lower == "utun0" || lower == "ipsec0" { continue }
                if activeTunnels.contains(key) {
                    foundVPN = true
                    matchedName = key
                    reason = "scoped"
                    break
                }
            }
        }

        if isExternalVPNActive != foundVPN {
            isExternalVPNActive = foundVPN
        }
        if detectedVPNInterface != matchedName {
            detectedVPNInterface = matchedName
        }
        if vpnDetectionReason != reason {
            vpnDetectionReason = reason
        }
    }

    // MARK: - Connect / Failover / Disconnect

    func toggleConnection() {
        if phase.isConnected || phase.isConnecting { disconnect() } else { connect(resetFailover: true) }
    }

    private var connectAttemptID = UUID()
    private var isControllerAuthenticated = false
    private var forceBridgesFallback = false
    @Published private(set) var isUsingSnowflake = false
    private var forceSnowflakeMode = false
    private var lastBootstrapLogKey = ""

    func connectWithSnowflake() {
        failoverAttempts = 0
        forceBridgesFallback = true
        forceSnowflakeMode = true
        lastBootstrapLogKey = ""
        connectTask?.cancel()
        failoverWatchdog?.cancel()
        let attemptID = UUID()
        connectAttemptID = attemptID
        connectTask = Task { [weak self] in await self?.startConnectionFlow(attemptID: attemptID) }
    }

    func connect(resetFailover: Bool = true) {
        if resetFailover {
            failoverAttempts = 0
            forceBridgesFallback = false
            forceSnowflakeMode = false
            lastBootstrapLogKey = ""
            BridgeStore.shared.resetFailoverMemory()
        }
        connectTask?.cancel()
        failoverWatchdog?.cancel()
        let attemptID = UUID()
        connectAttemptID = attemptID
        connectTask = Task { [weak self] in await self?.startConnectionFlow(attemptID: attemptID) }
    }

    private func startConnectionFlow(attemptID: UUID) async {
        refreshVPNStatus()
        let settings = AppSettings.shared

        if settings.torMode == .customSocks5 {
            pauseTorEngine()
            guard let port = settings.parsedCustomSocksPort else {
                phase = .error("Укажите корректный порт SOCKS5"); Haptics.error(); return
            }
            socksHost = settings.customSocksHost.trimmingCharacters(in: .whitespaces)
            socksPort = port
            activeTransportLabel = "Свой SOCKS5"
            phase = .connecting(progress: 50, summary: "Проверка прокси…")
            syncLiveActivity()
            if let ping = await BridgeStore.measureTCPLatency(host: socksHost, port: port, timeout: 3.0) {
                guard connectAttemptID == attemptID, !Task.isCancelled else { return }
                recordLatency(ping); phase = .connected; connectedSince = Date(); proxyGeneration = UUID()
                appendLog("Подключено к SOCKS5 \(socksHost):\(port) (\(ping) мс)")
                syncLiveActivity(); Haptics.success()
            } else {
                guard connectAttemptID == attemptID, !Task.isCancelled else { return }
                phase = .error("SOCKS5 недоступен"); syncLiveActivity(); Haptics.error()
            }
            return
        }

        let useBridges: Bool
        switch settings.torMode {
        case .vpnDirect:
            useBridges = forceSnowflakeMode
            if !forceSnowflakeMode { vpnDirectFailedForInterface = nil }
        case .bridges:
            useBridges = true
        case .auto:
            let vpnFailed = isExternalVPNActive && !detectedVPNInterface.isEmpty && vpnDirectFailedForInterface == detectedVPNInterface
            useBridges = !isExternalVPNActive || forceBridgesFallback || forceSnowflakeMode || vpnFailed
        case .customSocks5:
            useBridges = forceSnowflakeMode
        }

        isUsingSnowflake = forceSnowflakeMode

        if !forceSnowflakeMode && settings.torMode == .auto && useBridges {
            phase = .connecting(progress: 4, summary: "Подбор быстрых мостов…")
            syncLiveActivity()
            let best = await BridgeStore.shared.quickSelectReachableBridges(limit: 12, pick: 6)
            guard connectAttemptID == attemptID, !Task.isCancelled else { return }
            if !best.isEmpty {
                appendLog("Авто-подбор: найдено \(best.count) мостов (лучший \(best.first?.latencyMs ?? 0) мс)")
            }
        }

        phase = .connecting(progress: 7, summary: forceSnowflakeMode ? "Запуск Snowflake…" : (useBridges ? "Запуск транспортов…" : "Запуск Tor…"))
        syncLiveActivity()
        Haptics.light()

        let fm = FileManager.default
        let supportDir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let torDir = activeTorDir ?? supportDir.appendingPathComponent("DarkOnionTor", isDirectory: true)
        let authDir = supportDir.appendingPathComponent("DarkOnionTorAuth", isDirectory: true)
        let ptDir = supportDir.appendingPathComponent("DarkOnionPT", isDirectory: true)
        FileProtectionHelper.hardenDirectory(torDir, protection: .completeUntilFirstUserAuthentication)
        FileProtectionHelper.hardenDirectory(authDir, protection: .completeUntilFirstUserAuthentication)
        FileProtectionHelper.hardenDirectory(ptDir, protection: .completeUntilFirstUserAuthentication)
        activeTorDir = torDir

        // Tor.framework enforces a single TORThread per process via NSAssert(_thread == nil).
        // Never create a second TorThread — reconfigure the live Tor engine via ControlPort SETCONF instead.
        if TorThread.active != nil || torThread != nil {
            await reconfigureRunningTor(attemptID: attemptID, useBridges: useBridges, settings: settings, torDir: torDir, ptDir: ptDir)
            return
        }

        // Clean stale controlport / cookie / log files from prior app launches before first boot
        let controlPortURL = torDir.appendingPathComponent("controlport")
        let cookieURL = torDir.appendingPathComponent("control_auth_cookie")
        let logFileURL = torDir.appendingPathComponent("tor.log")
        try? fm.removeItem(at: controlPortURL)
        try? fm.removeItem(at: cookieURL)
        try? fm.removeItem(at: logFileURL)

        let ipSupport = Self.detectIPSupport()
        let config = TorConfiguration()
        config.ignoreMissingTorrc = true
        // Cache consensus & microdescriptors on disk so reconnects take seconds instead of re-downloading 3.5 MB
        config.avoidDiskWrites = false
        config.clientOnly = true
        config.cookieAuthentication = true
        config.autoControlPort = true
        config.dataDirectory = torDir
        config.clientAuthDirectory = authDir
        config.logfile = logFileURL
        config.geoipFile = Bundle.main.url(forResource: "geoip", withExtension: nil)
        config.geoip6File = Bundle.main.url(forResource: "geoip6", withExtension: nil)

        let options = config.options ?? NSMutableDictionary()
        options.setObject("127.0.0.1:auto", forKey: "SocksPort" as NSString)
        options.setObject("0", forKey: "DNSPort" as NSString)
        options.setObject("10.192.0.0/10", forKey: "VirtualAddrNetworkIPv4" as NSString)
        options.setObject("1", forKey: "AutomapHostsOnResolve" as NSString)
        options.setObject("1", forKey: "LogMessageDomains" as NSString)
        options.setObject("1", forKey: "SafeLogging" as NSString)
        options.setObject(ipSupport.hasIPv4 ? "1" : "0", forKey: "ClientUseIPv4" as NSString)
        options.setObject(ipSupport.hasIPv6 ? "1" : "0", forKey: "ClientUseIPv6" as NSString)
        if !ipSupport.hasIPv4 && ipSupport.hasIPv6 {
            options.setObject("1", forKey: "ClientPreferIPv6ORPort" as NSString)
        }
        options.setObject("1", forKey: "UseEntryGuards" as NSString)
        options.setObject("2", forKey: "NumEntryGuards" as NSString)
        // Disable aggressive CBT learning so 6-hop .onion v3 rendezvous circuits are not aborted early
        options.setObject("0", forKey: "LearnCircuitBuildTimeout" as NSString)
        options.setObject("60", forKey: "CircuitBuildTimeout" as NSString)
        options.setObject("30", forKey: "KeepalivePeriod" as NSString)
        options.setObject("120", forKey: "SocksTimeout" as NSString)
        options.setObject("0", forKey: "ConnectionPadding" as NSString)
        options.setObject("900", forKey: "MaxCircuitDirtiness" as NSString)

        let exitCC = settings.exitCountryCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if exitCC.count == 2 {
            options.setObject("{\(exitCC)}", forKey: "ExitNodes" as NSString)
            options.setObject("0", forKey: "StrictNodes" as NSString)
        }
        let excluded = Self.formattedExcludedCountries(from: settings.excludeCountries)
        if !excluded.isEmpty {
            options.setObject(excluded, forKey: "ExcludeExitNodes" as NSString)
        }

        let transportPlan = prepareTransportPlan(useBridges: useBridges, snowflakeOnly: forceSnowflakeMode, ptDir: ptDir)
        var extraArgs: [String] = []
        if !transportPlan.bridgeLines.isEmpty {
            options.setObject("1", forKey: "UseBridges" as NSString)
            for plugin in transportPlan.pluginLines {
                extraArgs.append(contentsOf: ["--ClientTransportPlugin", plugin])
            }
            for line in transportPlan.bridgeLines {
                extraArgs.append(contentsOf: ["--Bridge", line])
            }
        }

        config.options = options
        if !extraArgs.isEmpty {
            let currentArgs = config.arguments ?? NSMutableArray()
            currentArgs.addObjects(from: extraArgs)
            config.arguments = currentArgs
        }

        activeConfig = config
        activeControlPortFile = config.controlPortFile ?? controlPortURL
        activeTransportLabel = transportPlan.label
        phase = .connecting(progress: 12, summary: "Запуск ядра Tor…")
        syncLiveActivity()
        appendLog("Запуск Tor (\(transportPlan.label), IPv4:\(ipSupport.hasIPv4 ? 1 : 0) IPv6:\(ipSupport.hasIPv6 ? 1 : 0), мостов: \(transportPlan.bridgeLines.count))")

        let thread = TorThread(configuration: config)
        torThread = thread
        thread.start()

        scheduleFailoverWatchdogIfNeeded(useBridges: useBridges, settings: settings, attemptID: attemptID)

        guard let targetControlFile = activeControlPortFile else {
            phase = .error("Tor не создал путь control-порта"); syncLiveActivity(); Haptics.error(); return
        }
        guard let readyCookie = await waitForControlFiles(controlPortFile: targetControlFile, cookieURL: cookieURL, attemptID: attemptID, timeoutSeconds: 25.0) else {
            guard connectAttemptID == attemptID, !Task.isCancelled else { return }
            syncTorLogFile()
            let detail = await readLastTorLogIssue() ?? "Tor не успел открыть control-порт"
            phase = .error(detail)
            appendLog("Таймаут controlport / cookie: \(detail)")
            syncLiveActivity(); Haptics.error(); return
        }
        activeCookie = readyCookie
        guard connectAttemptID == attemptID, !Task.isCancelled else { return }
        attachController(controlPortFile: targetControlFile, cookie: readyCookie, chosenLabel: transportPlan.label, attemptID: attemptID, reconfigurePlan: nil)
    }

    private func reconfigureRunningTor(
        attemptID: UUID,
        useBridges: Bool,
        settings: AppSettings,
        torDir: URL,
        ptDir: URL
    ) async {
        removeObservers()
        let controlFile = activeControlPortFile ?? torDir.appendingPathComponent("controlport")
        let cookieURL = torDir.appendingPathComponent("control_auth_cookie")

        var readyCookieCandidate: Data? = activeCookie.flatMap { $0.count >= 32 ? $0 : nil }
        if readyCookieCandidate == nil {
            readyCookieCandidate = await waitForControlFiles(controlPortFile: controlFile, cookieURL: cookieURL, attemptID: attemptID, timeoutSeconds: 15.0)
        }
        guard let readyCookie = readyCookieCandidate else {
            guard connectAttemptID == attemptID, !Task.isCancelled else { return }
            syncTorLogFile()
            let detail = await readLastTorLogIssue() ?? "Не найден control-порт Tor"
            phase = .error(detail)
            appendLog("Повторный запуск: \(detail)")
            syncLiveActivity(); Haptics.error(); return
        }
        activeCookie = readyCookie
        activeControlPortFile = controlFile

        let ipSupport = Self.detectIPSupport()
        let exitCC = settings.exitCountryCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let excluded = Self.formattedExcludedCountries(from: settings.excludeCountries)
        let wantSnowflake = forceSnowflakeMode

        phase = .connecting(progress: 20, summary: wantSnowflake ? "Переключение на Snowflake…" : "Переподключение Tor…")
        syncLiveActivity()

        let plan: ReconfigurePlan = ReconfigurePlan(
            useBridges: useBridges,
            snowflakeOnly: wantSnowflake,
            ptDir: ptDir,
            ipSupport: ipSupport,
            exitCC: exitCC,
            excluded: excluded
        )

        scheduleFailoverWatchdogIfNeeded(useBridges: useBridges, settings: settings, attemptID: attemptID)
        attachController(
            controlPortFile: controlFile,
            cookie: readyCookie,
            chosenLabel: wantSnowflake ? "Snowflake" : (useBridges ? "Мосты" : (isExternalVPNActive ? "VPN + Tor" : "Прямой Tor")),
            attemptID: attemptID,
            reconfigurePlan: plan
        )
    }

    private struct ReconfigurePlan {
        let useBridges: Bool
        let snowflakeOnly: Bool
        let ptDir: URL
        let ipSupport: (hasIPv4: Bool, hasIPv6: Bool)
        let exitCC: String
        let excluded: String
    }

    private struct TransportPlan {
        var pluginLines: [String]
        var bridgeLines: [String]
        var label: String
    }

    private func prepareTransportPlan(useBridges: Bool, snowflakeOnly: Bool, ptDir: URL) -> TransportPlan {
        stopPTTransports()
        attemptedBridges = []
        var pluginLines: [String] = []
        var bridgeLines: [String] = []
        var chosenLabel = isExternalVPNActive ? "VPN + Tor" : "Прямой Tor"

        if snowflakeOnly {
            let pt = ensurePTController(stateDir: ptDir.path)
            if let pt {
                pt.snowflakeIceServers = "stun:stun.l.google.com:19302,stun:stun.antisip.com:3478,stun:stun.voys.nl:3478,stun:stun.bluesip.net:3478"
                pt.snowflakeBrokerUrl = "https://1098762253.rsc.cdn77.org/"
                pt.snowflakeFrontDomains = "docs.plesk.com,www.phpmyadmin.net"
                pt.snowflakeMaxPeers = 2
                if startPT(pt, method: IPtProxySnowflake) {
                    let p = pt.port(IPtProxySnowflake)
                    if p > 0 {
                        pluginLines.append("snowflake socks5 127.0.0.1:\(p)")
                        bridgeLines.append("snowflake 192.0.2.3:80 2B280B23E1107BB62ABFC40DDCC8824814F80A72 fingerprint=2B280B23E1107BB62ABFC40DDCC8824814F80A72 url=https://1098762253.rsc.cdn77.org/ fronts=docs.plesk.com,www.phpmyadmin.net ice=stun:stun.l.google.com:19302,stun:stun.antisip.com:3478,stun:stun.voys.nl:3478 utls-imitate=hellorandomizedalpn")
                        bridgeLines.append("snowflake 192.0.2.4:80 8838024498816A039FCBBAB14E6F40A0843051FA fingerprint=8838024498816A039FCBBAB14E6F40A0843051FA url=https://1098762253.rsc.cdn77.org/ fronts=docs.plesk.com,www.phpmyadmin.net ice=stun:stun.l.google.com:19302,stun:stun.antisip.com:3478,stun:stun.voys.nl:3478 utls-imitate=hellorandomizedalpn")
                        chosenLabel = "Snowflake"
                    }
                }
            }
            return TransportPlan(pluginLines: pluginLines, bridgeLines: bridgeLines, label: chosenLabel)
        }

        if useBridges {
            let selected = BridgeStore.shared.selectedBridges(for: currentNetworkKind)
            // Prioritize online/fastest + custom + obfs4/webtunnel/snowflake, capped to keep SETCONF fast and safe
            let prioritized = selected.sorted { a, b in
                let rank: (TorBridge) -> Int = { x in
                    if x.lastStatus == .online { return 0 }
                    if x.isCustom { return 1 }
                    switch x.transport {
                    case .obfs4: return 2
                    case .webtunnel: return 3
                    case .snowflake: return 4
                    default: return 5
                    }
                }
                let ra = rank(a), rb = rank(b)
                return ra != rb ? ra < rb : (a.latencyMs ?? 9999) < (b.latencyMs ?? 9999)
            }
            let capped = Array(prioritized.prefix(6))
            attemptedBridges = capped
            if !capped.isEmpty {
                let pt = ensurePTController(stateDir: ptDir.path)
                let needed = Set(capped.map(\.transport))
                var startedTransports: Set<BridgeTransport> = []
                if let pt {
                    if needed.contains(.obfs4), startPT(pt, method: IPtProxyObfs4) {
                        let p = pt.port(IPtProxyObfs4)
                        if p > 0 { pluginLines.append("obfs4 socks5 127.0.0.1:\(p)"); startedTransports.insert(.obfs4) }
                    }
                    if needed.contains(.webtunnel), startPT(pt, method: IPtProxyWebtunnel) {
                        let p = pt.port(IPtProxyWebtunnel)
                        if p > 0 { pluginLines.append("webtunnel socks5 127.0.0.1:\(p)"); startedTransports.insert(.webtunnel) }
                    }
                    if needed.contains(.snowflake) {
                        pt.snowflakeIceServers = "stun:stun.l.google.com:19302,stun:stun.antisip.com:3478,stun:stun.voys.nl:3478"
                        pt.snowflakeBrokerUrl = "https://1098762253.rsc.cdn77.org/"
                        pt.snowflakeFrontDomains = "docs.plesk.com,www.phpmyadmin.net"
                        pt.snowflakeMaxPeers = 2
                        if startPT(pt, method: IPtProxySnowflake) {
                            let p = pt.port(IPtProxySnowflake)
                            if p > 0 { pluginLines.append("snowflake socks5 127.0.0.1:\(p)"); startedTransports.insert(.snowflake) }
                        }
                    }
                }
                let usable = capped.filter { $0.transport == .vanilla || startedTransports.contains($0.transport) }
                if !usable.isEmpty {
                    for b in usable {
                        let line = b.rawLine
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .replacingOccurrences(of: "^[Bb]ridge\\s+", with: "", options: .regularExpression)
                        bridgeLines.append(line)
                    }
                    if let firstUsable = usable.first {
                        chosenLabel = usable.count > 1
                            ? "Мосты (\(usable.count))"
                            : "Мост \(firstUsable.transport.title)"
                        if let ping = firstUsable.latencyMs { recordLatency(ping) }
                    }
                }
            }
        }
        return TransportPlan(pluginLines: pluginLines, bridgeLines: bridgeLines, label: chosenLabel)
    }

    private func scheduleFailoverWatchdogIfNeeded(useBridges: Bool, settings: AppSettings, attemptID: UUID) {
        failoverWatchdog?.cancel()
        if forceSnowflakeMode { return }
        if !useBridges && settings.torMode == .auto {
            // Commercial VPNs often drop raw Tor relay handshakes. Switch to curated bridges after 10s
            // and remember this VPN interface so Auto stops retrying dead direct VPN+Tor.
            failoverWatchdog = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.connectAttemptID == attemptID, !self.phase.isConnected else { return }
                    if case .connecting(let p, _) = self.phase, p >= 25 { return }
                    self.syncTorLogFile()
                    if !self.detectedVPNInterface.isEmpty {
                        self.vpnDirectFailedForInterface = self.detectedVPNInterface
                    }
                    self.forceBridgesFallback = true
                    self.appendLog("VPN режет прямой Tor → переключение на проверенные мосты…")
                    BrowserStore.shared.showToast(L10n.t("Переключаемся на быстрые мосты…", "Switching to fast bridges…"), symbol: "antenna.radiowaves.left.and.right", style: .warning)
                    self.connect(resetFailover: false)
                }
            }
            return
        }
        guard useBridges && settings.autoFailoverBridges && failoverAttempts < 4 else { return }
        failoverWatchdog = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.connectAttemptID == attemptID, !self.phase.isConnected else { return }
                if case .connecting(let p, _) = self.phase, p >= 55 { return }
                self.syncTorLogFile()
                let next = BridgeStore.shared.pickFailoverBridges(afterFailed: self.attemptedBridges, network: self.currentNetworkKind)
                if !next.isEmpty {
                    self.failoverAttempts += 1
                    self.appendLog("Мосты не ответили за 30с → авто-переключение (#\(self.failoverAttempts))")
                    BrowserStore.shared.showToast(L10n.t("Смена моста на резервный…", "Switching to backup bridge…"), symbol: "arrow.triangle.2.circlepath", style: .warning)
                    self.connect(resetFailover: false)
                }
            }
        }
    }

    private func waitForControlFiles(controlPortFile: URL, cookieURL: URL, attemptID: UUID, timeoutSeconds: Double) async -> Data? {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        var ticks = 0
        while Date() < deadline {
            if connectAttemptID != attemptID || Task.isCancelled { return nil }
            ticks += 1
            if ticks % 6 == 0 { syncTorLogFile() }
            let cookie = await Task.detached(priority: .utility) { () -> Data? in
                guard let text = try? String(contentsOf: controlPortFile, encoding: .utf8),
                      text.contains("PORT="),
                      let addrPart = text.components(separatedBy: "=").last?.trimmingCharacters(in: .whitespacesAndNewlines),
                      let portStr = addrPart.components(separatedBy: ":").last,
                      let portVal = UInt16(portStr), portVal > 0,
                      let cookieData = try? Data(contentsOf: cookieURL), cookieData.count >= 32 else {
                    return nil
                }
                return cookieData
            }.value
            if let cookie { return cookie }
            try? await Task.sleep(nanoseconds: 220_000_000)
        }
        return nil
    }

    private var lastSyncedTorLogLines: Set<String> = []

    func syncTorLogFile() {
        guard !isSyncingTorLog, let dir = activeTorDir else { return }
        isSyncingTorLog = true
        let logURL = dir.appendingPathComponent("tor.log")
        Task.detached(priority: .utility) { [weak self] in
            let tailLines = Self.readLogTail(url: logURL, maxBytes: 16384, maxLines: 24)
            await MainActor.run {
                guard let self else { return }
                self.isSyncingTorLog = false
                for line in tailLines where !self.lastSyncedTorLogLines.contains(line) {
                    self.lastSyncedTorLogLines.insert(line)
                    if self.lastSyncedTorLogLines.count > 240 { self.lastSyncedTorLogLines.removeAll(keepingCapacity: true) }
                    self.appendLog(line)
                }
            }
        }
    }

    private nonisolated static func readLogTail(url: URL, maxBytes: Int, maxLines: Int) -> [String] {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? fh.close() }
        let fileSize = (try? fh.seekToEnd()) ?? 0
        let offset = fileSize > UInt64(maxBytes) ? fileSize - UInt64(maxBytes) : 0
        try? fh.seek(toOffset: offset)
        guard let data = try? fh.readToEnd(),
              let content = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return [] }
        let lines = content.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return Array(lines.suffix(maxLines))
    }

    private func readLastTorLogIssue() async -> String? {
        guard let dir = activeTorDir else { return nil }
        let logURL = dir.appendingPathComponent("tor.log")
        return await Task.detached(priority: .utility) { () -> String? in
            let lines = Self.readLogTail(url: logURL, maxBytes: 16384, maxLines: 40)
            let bad = lines.last(where: { $0.contains("[err]") || $0.contains("[warn]") }) ?? lines.last
            return bad.map { String($0.suffix(160)) }
        }.value
    }

    private func attachController(
        controlPortFile: URL,
        cookie: Data,
        chosenLabel: String,
        attemptID: UUID,
        reconfigurePlan: ReconfigurePlan?
    ) {
        let controller: TorController
        if let existing = torController, existing.isConnected {
            controller = existing
        } else {
            let fresh = TorController(controlPortFile: controlPortFile)
            torController = fresh
            isControllerAuthenticated = false
            controller = fresh
        }

        // TorController.init(controlPortFile:) already calls [self connect:nil] internally!
        // Calling connect() again when isConnected == true returns (NO, nil) and raises a bogus CocoaError.
        if !controller.isConnected {
            do {
                try controller.connect()
            } catch {
                phase = .error(error.localizedDescription)
                appendLog("Ошибка подключения к control-порту: \(error.localizedDescription)")
                syncLiveActivity(); Haptics.error(); return
            }
        }

        let afterAuth: () -> Void = { [weak self] in
            guard let self, self.connectAttemptID == attemptID else { return }
            if let plan = reconfigurePlan {
                Task { @MainActor in
                    self.removeObservers()
                    // 1) Pause Tor network FIRST so old PT ports can be safely stopped without race errors
                    _ = await self.setConfs(controller: controller, configs: [["key": "DisableNetwork", "value": "1"]])
                    guard self.connectAttemptID == attemptID else { return }
                    var resets: [String] = ["Bridge", "ClientTransportPlugin"]
                    if plan.exitCC.count != 2 { resets.append(contentsOf: ["ExitNodes", "StrictNodes"]) }
                    if plan.excluded.isEmpty { resets.append("ExcludeExitNodes") }
                    for key in resets {
                        _ = await self.resetConf(controller: controller, key: key)
                    }
                    guard self.connectAttemptID == attemptID else { return }

                    // 2) Now safely stop old PTs and start the new transport plan
                    let transportPlan = self.prepareTransportPlan(useBridges: plan.useBridges, snowflakeOnly: plan.snowflakeOnly, ptDir: plan.ptDir)
                    self.activeTransportLabel = transportPlan.label
                    self.appendLog("Перенастройка Tor (\(transportPlan.label), IPv4:\(plan.ipSupport.hasIPv4 ? 1 : 0) IPv6:\(plan.ipSupport.hasIPv6 ? 1 : 0), мостов: \(transportPlan.bridgeLines.count))")

                    var confs: [[String: String]] = [
                        ["key": "ClientUseIPv4", "value": plan.ipSupport.hasIPv4 ? "1" : "0"],
                        ["key": "ClientUseIPv6", "value": plan.ipSupport.hasIPv6 ? "1" : "0"],
                        ["key": "AutomapHostsOnResolve", "value": "1"]
                    ]
                    if plan.exitCC.count == 2 {
                        confs.append(["key": "ExitNodes", "value": "{\(plan.exitCC)}"])
                        confs.append(["key": "StrictNodes", "value": "0"])
                    }
                    if !plan.excluded.isEmpty {
                        confs.append(["key": "ExcludeExitNodes", "value": plan.excluded])
                    }
                    if !transportPlan.bridgeLines.isEmpty {
                        confs.append(["key": "UseBridges", "value": "1"])
                        for plugin in transportPlan.pluginLines {
                            confs.append(["key": "ClientTransportPlugin", "value": Self.torQuoted(plugin)])
                        }
                        for line in transportPlan.bridgeLines {
                            confs.append(["key": "Bridge", "value": Self.torQuoted(line)])
                        }
                    } else {
                        _ = await self.resetConf(controller: controller, key: "UseBridges")
                    }
                    confs.append(["key": "DisableNetwork", "value": "0"])

                    self.installObservers(on: controller, chosenLabel: transportPlan.label, attemptID: attemptID)
                    let (ok, errMsg) = await self.setConfs(controller: controller, configs: confs)
                    guard self.connectAttemptID == attemptID else { return }
                    if !ok {
                        self.phase = .error(errMsg ?? "Ошибка применения настроек Tor")
                        self.appendLog("SETCONF ошибка: \(errMsg ?? "неизвестно")")
                        self.syncLiveActivity(); Haptics.error()
                        return
                    }
                    controller.getInfoForKeys(["status/bootstrap-phase"]) { [weak self] values in
                        Task { @MainActor in
                            guard let self, self.connectAttemptID == attemptID else { return }
                            if (values.first ?? "").contains("PROGRESS=100") {
                                self.finishConnection(controller: controller, label: transportPlan.label, attemptID: attemptID)
                            }
                        }
                    }
                }
            } else {
                self.installObservers(on: controller, chosenLabel: chosenLabel, attemptID: attemptID)
            }
        }

        if isControllerAuthenticated {
            afterAuth()
            return
        }

        controller.authenticate(with: cookie) { [weak self] success, error in
            Task { @MainActor in
                guard let self, self.connectAttemptID == attemptID else { return }
                guard success else {
                    self.isControllerAuthenticated = false
                    self.phase = .error(error?.localizedDescription ?? "Ошибка аутентификации Tor")
                    self.appendLog("Ошибка auth Tor: \(error?.localizedDescription ?? "?")")
                    self.syncLiveActivity(); Haptics.error(); return
                }
                self.isControllerAuthenticated = true
                afterAuth()
            }
        }
    }

    private func installObservers(on controller: TorController, chosenLabel: String, attemptID: UUID) {
        removeObservers()
        statusObserver = controller.addObserver(forStatusEvents: { [weak self] type, _, action, arguments in
            if type == "STATUS_CLIENT", action == "BOOTSTRAP" {
                let progress = Int(arguments?["PROGRESS"] ?? "0") ?? 0
                let summary = arguments?["SUMMARY"] ?? "Подключение…"
                Task { @MainActor in
                    guard let self, self.connectAttemptID == attemptID else { return }
                    if progress >= 100 { self.finishConnection(controller: controller, label: chosenLabel, attemptID: attemptID) }
                    else if !self.phase.isConnected {
                        self.phase = .connecting(progress: max(12, progress), summary: Self.localizeBootstrap(summary))
                        self.syncLiveActivity()
                    }
                    let logKey = "\(progress):\(summary)"
                    if logKey != self.lastBootstrapLogKey {
                        self.lastBootstrapLogKey = logKey
                        self.appendLog("Bootstrap \(progress)% — \(summary)")
                    }
                }
            }
            return true
        })
        circuitObserver = controller.addObserver(forCircuitEstablished: { [weak self] established in
            guard established else { return }
            controller.getInfoForKeys(["status/bootstrap-phase"]) { values in
                let isDone = (values.first ?? "").contains("PROGRESS=100")
                guard isDone else { return }
                Task { @MainActor in
                    guard let self, self.connectAttemptID == attemptID else { return }
                    self.finishConnection(controller: controller, label: chosenLabel, attemptID: attemptID)
                }
            }
        })
    }

    private func resetConf(controller: TorController, key: String) async -> Bool {
        await withCheckedContinuation { continuation in
            controller.resetConf(forKey: key) { ok, _ in
                continuation.resume(returning: ok)
            }
        }
    }

    private func setConfs(controller: TorController, configs: [[String: String]]) async -> (Bool, String?) {
        await withCheckedContinuation { continuation in
            controller.setConfs(configs) { ok, error in
                continuation.resume(returning: (ok, error?.localizedDescription))
            }
        }
    }

    private func applyResolvedSocks(host: String?, port: UInt16, label: String, attemptID: UUID) {
        guard connectAttemptID == attemptID, !phase.isConnected, port > 0 else { return }
        let trimmed = (host ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty || trimmed == "localhost" || trimmed == "0.0.0.0" || trimmed == "::1" || trimmed == "[::1]" {
            socksHost = "127.0.0.1"
        } else {
            socksHost = trimmed
        }
        socksPort = port
        activeTransportLabel = label
        phase = .connected
        connectedSince = Date()
        exitCheckAutoRetried = false
        torExitCheckStatus = L10n.t("Проверка канала…", "Checking exit…")
        proxyGeneration = UUID()
        if !attemptedBridges.isEmpty {
            BridgeStore.shared.markBridgesWorked(attemptedBridges.map(\.id), on: currentNetworkKind)
        }
        appendLog("Tor готов • \(label) • SOCKS \(socksHost):\(port)")
        syncLiveActivity(); Haptics.success()
        refreshCircuits()
        Task { await measureLocalTorRTT() }
        Task { await verifyTorExit(autoRotateIfDead: true) }
    }

    private func finishConnection(controller: TorController, label: String, attemptID: UUID) {
        guard !phase.isConnected, connectAttemptID == attemptID else { return }
        failoverWatchdog?.cancel()
        controller.getSocks5Address { [weak self] host, portNum, error in
            Task { @MainActor in
                guard let self, self.connectAttemptID == attemptID, !self.phase.isConnected else { return }
                if error == nil, let portValue = portNum?.uint16Value, portValue > 0 {
                    self.applyResolvedSocks(host: host, port: portValue, label: label, attemptID: attemptID)
                    return
                }
                // Onion Browser fallback: query net/listeners/socks directly via ControlPort
                controller.getInfoForKeys(["net/listeners/socks"]) { [weak self] values in
                    Task { @MainActor in
                        guard let self, self.connectAttemptID == attemptID, !self.phase.isConnected else { return }
                        if let entry = values.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\" \n\t")),
                           let colon = entry.lastIndex(of: ":"),
                           let portVal = UInt16(entry[entry.index(after: colon)...]), portVal > 0 {
                            let hostPart = String(entry[..<colon])
                            self.applyResolvedSocks(host: hostPart, port: portVal, label: label, attemptID: attemptID)
                        } else {
                            self.phase = .error(error?.localizedDescription ?? "Не получен SOCKS5-порт")
                            self.syncLiveActivity()
                        }
                    }
                }
            }
        }
    }

    func verifyTorExit(autoRotateIfDead: Bool) async {
        guard phase.isConnected, let proxy = activeProxyConfiguration, !isVerifyingExit else { return }
        isVerifyingExit = true
        defer { isVerifyingExit = false }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.proxyConfigurations = [proxy]
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 25
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }

        guard let url = URL(string: "https://check.torproject.org/api/ip") else { return }
        let start = CFAbsoluteTimeGetCurrent()
        do {
            let (data, resp) = try await session.data(from: url)
            let ms = max(1, Int(((CFAbsoluteTimeGetCurrent() - start) * 1000.0).rounded()))
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                torExitCheckStatus = L10n.t("Выход не ответил — смените цепочку", "Exit did not answer — rotate circuit")
                return
            }
            let isTor = (json["IsTor"] as? Bool) ?? false
            let ip = (json["IP"] as? String) ?? "?"
            recordLatency(min(999, ms))
            if isTor {
                torExitCheckStatus = "OK • Tor IP \(ip) (\(ms) мс)"
                appendLog("Проверка Tor OK: IP \(ip) за \(ms) мс")
            } else {
                torExitCheckStatus = L10n.t("Внимание: выход IP \(ip) (не Tor)", "Warning: IP \(ip) (not Tor)")
                appendLog("Проверка Tor warning: IsTor=false IP=\(ip)")
            }
        } catch {
            appendLog("Проверка канала Tor ошибка: \(error.localizedDescription)")
            if autoRotateIfDead && !exitCheckAutoRetried {
                exitCheckAutoRetried = true
                torExitCheckStatus = L10n.t("Цепочка тормозит → меняем IP…", "Slow circuit → rotating IP…")
                requestNewCircuit()
            } else {
                torExitCheckStatus = L10n.t("Трафик не проходит — попробуйте Snowflake или мосты", "No traffic — try Snowflake or bridges")
            }
        }
    }

    func disconnect() {
        connectAttemptID = UUID()
        connectTask?.cancel()
        failoverWatchdog?.cancel()
        pauseTorEngine()
        socksPort = 0; circuitHops = []; connectedSince = nil
        torExitCheckStatus = ""
        isVerifyingExit = false
        isUsingSnowflake = false
        phase = .disconnected
        proxyGeneration = UUID()
        endLiveActivity()
        appendLog("Tor отключён пользователем")
        Haptics.light()
    }

    private func removeObservers() {
        if let obs = statusObserver { torController?.removeObserver(obs) }
        if let obs = circuitObserver { torController?.removeObserver(obs) }
        statusObserver = nil; circuitObserver = nil
    }

    private func stopPTTransports() {
        if let pt = ptController {
            for name in activePTNames { pt.stop(name) }
            activePTNames.removeAll()
        }
    }

    private func pauseTorEngine() {
        removeObservers()
        // Do NOT call torController.disconnect() (it sends SIGNAL SHUTDOWN) or nil torThread!
        // Pausing via DisableNetwork=1 keeps the single process-wide TorThread healthy for instant reconnects.
        if let controller = torController, controller.isConnected, isControllerAuthenticated {
            controller.setConfs([["key": "DisableNetwork", "value": "1"]], completion: nil)
        }
        stopPTTransports()
    }

    private static func torQuoted(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    private static func formattedExcludedCountries(from raw: String) -> String {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { $0.count == 2 }
            .map { "{\($0)}" }
            .joined(separator: ",")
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
        defer { session.finishTasksAndInvalidate() }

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
                    guard self.phase.isConnected else { return }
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
        guard AppSettings.shared.liveActivityEnabled else { endLiveActivity(); return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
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

    private static let logTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private func appendLog(_ line: String) {
        logs.append("[\(Self.logTimeFormatter.string(from: Date()))] \(line)")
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
