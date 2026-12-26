import Foundation
import Network
import Combine

@MainActor
final class BridgeStore: ObservableObject {
    static let shared = BridgeStore()

    @Published var bridges: [TorBridge] = []
    @Published var isUpdating: Bool = false
    @Published var isTesting: Bool = false
    @Published var testProgress: Double = 0
    @Published var lastUpdatedAt: Date?
    @Published var lastSourceName: String = "Встроенная база РФ"
    @Published var lastStatusMessage: String?

    private let legacyStorageKeyV1 = "DarkOnion.Bridges.v1"
    private let legacyStorageKeyV2 = "DarkOnion.Bridges.v2"
    private let storageKey = "DarkOnion.Bridges.v3"
    private let updatedAtKey = "DarkOnion.Bridges.UpdatedAt"
    private let sourceNameKey = "DarkOnion.Bridges.SourceName"
    private var failedBridgeIDs: Set<UUID> = []

    private let defaultMirrors: [(name: String, url: String)] = [
        ("GitLab RU obfs4", "https://gitlab.com/igareck/vpn-configs-for-russia/-/raw/main/TOR-BRIDGES/TOR_BRIDGES_OBFS4.txt"),
        ("GitLab RU Top-100", "https://gitlab.com/igareck/vpn-configs-for-russia/-/raw/main/TOR-BRIDGES/TOR_BRIDGES_TOP100.txt"),
        ("GitLab RU WebTunnel", "https://gitlab.com/igareck/vpn-configs-for-russia/-/raw/main/TOR-BRIDGES/TOR_BRIDGES_WEBTUNNEL.txt"),
        ("GitHub RU obfs4", "https://raw.githubusercontent.com/igareck/vpn-configs-for-russia/main/TOR-BRIDGES/TOR_BRIDGES_OBFS4.txt"),
        ("GitHub RU Top-100", "https://raw.githubusercontent.com/igareck/vpn-configs-for-russia/main/TOR-BRIDGES/TOR_BRIDGES_TOP100.txt"),
        ("GitHub RU WebTunnel", "https://raw.githubusercontent.com/igareck/vpn-configs-for-russia/main/TOR-BRIDGES/TOR_BRIDGES_WEBTUNNEL.txt")
    ]
    private let moatBuiltinURL = URL(string: "https://bridges.torproject.org/moat/circumvention/builtin")!

    private init() {
        load()
        if bridges.isEmpty {
            seedFromBundle()
            // Preserve user-added custom bridges from v2 / v1
            var customs: [TorBridge] = []
            var existing = Set(bridges.map(\.rawLine))
            for legacyKey in [legacyStorageKeyV2, legacyStorageKeyV1] {
                if let old = SecureCryptoBox.loadEncrypted([TorBridge].self, forKey: legacyKey) {
                    for b in old where b.isCustom && existing.insert(b.rawLine).inserted {
                        customs.append(b)
                    }
                }
            }
            if !customs.isEmpty {
                bridges.insert(contentsOf: customs, at: 0)
                save()
            }
        }
    }

    private func load() {
        if let decoded = SecureCryptoBox.loadEncrypted([TorBridge].self, forKey: storageKey), !decoded.isEmpty {
            bridges = decoded
        }
        lastUpdatedAt = UserDefaults.standard.object(forKey: updatedAtKey) as? Date
        if let source = UserDefaults.standard.string(forKey: sourceNameKey), !source.isEmpty { lastSourceName = source }
    }

    func save() {
        SecureCryptoBox.saveEncrypted(bridges, forKey: storageKey)
        UserDefaults.standard.set(lastUpdatedAt, forKey: updatedAtKey)
        UserDefaults.standard.set(lastSourceName, forKey: sourceNameKey)
    }

    func seedFromBundle() {
        guard let url = Bundle.main.url(forResource: "bridges_ru", withExtension: nil) ?? Bundle.main.url(forResource: "bridges_ru", withExtension: "txt"),
              let content = try? String(contentsOf: url, encoding: .utf8) else { return }
        let parsed = Self.parseBridgeLines(content, isCustom: false)
        guard !parsed.isEmpty else { return }
        bridges = parsed
        // Pre-select a tight, fast set of verified bridges (5 obfs4 + 1 live webtunnel) for rapid bootstrap
        var obfsCount = 0
        var wtCount = 0
        for idx in bridges.indices {
            if bridges[idx].transport == .obfs4 && obfsCount < 5 {
                bridges[idx].isSelected = true
                obfsCount += 1
            } else if bridges[idx].transport == .webtunnel && wtCount < 1 {
                bridges[idx].isSelected = true
                wtCount += 1
            }
        }
        lastSourceName = "Проверенная база РФ (v3)"
        save()
    }

    // MARK: - Wi-Fi / Cellular Memory & Auto-Failover

    func markBridgesWorked(_ ids: [UUID], on network: NetworkKind) {
        let set = Set(ids)
        for idx in bridges.indices where set.contains(bridges[idx].id) {
            if network == .wifi { bridges[idx].workedOnWifi = true }
            if network == .cellular { bridges[idx].workedOnCellular = true }
        }
        save()
    }

    func resetFailoverMemory() {
        failedBridgeIDs.removeAll()
    }

    func pickFailoverBridges(afterFailed current: [TorBridge], network: NetworkKind) -> [TorBridge] {
        for b in current { failedBridgeIDs.insert(b.id) }
        let pool = bridges.filter { $0.isEnabled && !failedBridgeIDs.contains($0.id) && $0.lastStatus != .offline }
        let preferred = pool.filter { network == .wifi ? $0.workedOnWifi : ($0.workedOnCellular) }
        let sorted = (preferred.isEmpty ? pool : preferred).sorted { ($0.latencyMs ?? 500) < ($1.latencyMs ?? 500) }
        let next = Array(sorted.prefix(3))
        if !next.isEmpty {
            let nextIDs = Set(next.map(\.id))
            for idx in bridges.indices { bridges[idx].isSelected = nextIDs.contains(bridges[idx].id) }
            save()
        }
        return next
    }

    func selectedBridges(for network: NetworkKind = .other) -> [TorBridge] {
        let picked = bridges.filter { $0.isSelected && $0.isEnabled }
        if !picked.isEmpty { return picked }
        if network == .wifi {
            let wifiBest = bridges.filter { $0.workedOnWifi && $0.isEnabled }
            if !wifiBest.isEmpty { return Array(wifiBest.prefix(3)) }
        } else if network == .cellular {
            let lteBest = bridges.filter { $0.workedOnCellular && $0.isEnabled }
            if !lteBest.isEmpty { return Array(lteBest.prefix(3)) }
        }
        let online = bridges.filter { $0.lastStatus == .online && $0.isEnabled }.sorted { ($0.latencyMs ?? 9999) < ($1.latencyMs ?? 9999) }
        if !online.isEmpty { return Array(online.prefix(3)) }
        let preferObfs4 = AppSettings.shared.preferObfs4OverWebTunnel
        let filtered = bridges.filter { $0.isEnabled && $0.transport == (preferObfs4 ? .obfs4 : .webtunnel) }
        return Array((filtered.isEmpty ? bridges : filtered).prefix(3))
    }

    // MARK: - Parser

    static func parseBridgeLines(_ rawText: String, isCustom: Bool) -> [TorBridge] {
        var result: [TorBridge] = []
        var seen = Set<String>()
        for raw in rawText.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix("//") else { continue }
            if line.lowercased().hasPrefix("bridge ") { line = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
            guard seen.insert(line).inserted, let bridge = buildBridge(from: line, isCustom: isCustom) else { continue }
            result.append(bridge)
        }
        return result
    }

    private static func buildBridge(from line: String, isCustom: Bool) -> TorBridge? {
        let tokens = line.split(separator: " ").map(String.init)
        guard tokens.count >= 2 else { return nil }
        let transport: BridgeTransport
        let addressToken: String
        switch tokens[0].lowercased() {
        case "obfs4": transport = .obfs4; addressToken = tokens[1]
        case "webtunnel": transport = .webtunnel; addressToken = tokens[1]
        case "snowflake": transport = .snowflake; addressToken = tokens[1]
        case "meek_lite", "meek": transport = .vanilla; addressToken = tokens[1]
        default: transport = .vanilla; addressToken = tokens[0]
        }
        var (testHost, testPort) = splitHostPort(addressToken)
        var displayAddress = addressToken
        if transport == .webtunnel,
           let urlToken = tokens.first(where: { $0.lowercased().hasPrefix("url=") }),
           let urlStr = urlToken.split(separator: "=", maxSplits: 1).last,
           let parsedURL = URL(string: String(urlStr)),
           let realHost = parsedURL.host, !realHost.isEmpty {
            testHost = realHost
            testPort = UInt16(parsedURL.port ?? (parsedURL.scheme == "http" ? 80 : 443))
            displayAddress = realHost
        }
        if transport == .snowflake {
            testHost = "snowflake-broker.torproject.net"
            testPort = 443
            displayAddress = "Snowflake WebRTC"
        }
        guard !testHost.isEmpty, testPort > 0 else { return nil }
        return TorBridge(rawLine: line, transport: transport, displayAddress: displayAddress, testHost: testHost, testPort: testPort, isCustom: isCustom)
    }

    private static func splitHostPort(_ token: String) -> (String, UInt16) {
        if token.hasPrefix("["), let closeIdx = token.firstIndex(of: "]") {
            let host = String(token[token.index(after: token.startIndex)..<closeIdx])
            let after = token[token.index(after: closeIdx)...]
            if after.hasPrefix(":"), let port = UInt16(after.dropFirst()) { return (host, port) }
            return (host, 443)
        }
        guard let lastColon = token.lastIndex(of: ":") else { return ("", 0) }
        guard let port = UInt16(token[token.index(after: lastColon)...]) else { return ("", 0) }
        return (String(token[..<lastColon]), port)
    }

    // MARK: - Manual Management

    @discardableResult
    func addCustomBridges(text: String) -> Int {
        let parsed = Self.parseBridgeLines(text, isCustom: true)
        guard !parsed.isEmpty else { return 0 }
        let existing = Set(bridges.map(\.rawLine))
        var added = 0
        for var b in parsed where !existing.contains(b.rawLine) {
            b.isSelected = true
            bridges.insert(b, at: 0)
            added += 1
        }
        if added > 0 { save(); Haptics.success() }
        return added
    }

    func toggleSelection(for bridge: TorBridge) {
        guard let idx = bridges.firstIndex(where: { $0.id == bridge.id }) else { return }
        bridges[idx].isSelected.toggle()
        save(); Haptics.selection()
    }

    func selectOnly(_ bridge: TorBridge) {
        for idx in bridges.indices { bridges[idx].isSelected = (bridges[idx].id == bridge.id) }
        save(); Haptics.success()
    }

    func setSelectionForAll(matching filter: BridgeTransport, selected: Bool) {
        var changed = false
        for idx in bridges.indices {
            let b = bridges[idx]
            let matches: Bool
            switch filter {
            case .all: matches = true
            case .custom: matches = b.isCustom
            default: matches = (b.transport == filter)
            }
            if matches && bridges[idx].isSelected != selected {
                bridges[idx].isSelected = selected
                changed = true
            }
        }
        if changed {
            save()
            Haptics.selection()
        }
    }

    func delete(bridge: TorBridge) {
        bridges.removeAll { $0.id == bridge.id }
        save()
    }

    func exportText() -> String { bridges.map(\.rawLine).joined(separator: "\n") }

    // MARK: - Network Updater

    func updateFromNetwork(customURLString: String? = nil) async {
        guard !isUpdating else { return }
        isUpdating = true
        lastStatusMessage = "Загружаем свежие мосты…"
        defer { isUpdating = false }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config)
        var merged: [TorBridge] = []
        var sourcesHit: [String] = []

        let customTrimmed = (customURLString ?? AppSettings.shared.bridgeFeedURL).trimmingCharacters(in: .whitespacesAndNewlines)
        if !customTrimmed.isEmpty, let customURL = URL(string: customTrimmed), ["https", "http"].contains(customURL.scheme?.lowercased() ?? "") {
            if let text = await fetchText(url: customURL, session: session) {
                let parsed = Self.parseBridgeLines(text, isCustom: true)
                if !parsed.isEmpty { merged.append(contentsOf: parsed); sourcesHit.append("Свой URL") }
            }
        }
        for mirror in defaultMirrors {
            if sourcesHit.contains(where: { $0.hasPrefix("GitLab") }) && mirror.name.hasPrefix("GitHub") { continue }
            guard let url = URL(string: mirror.url), let text = await fetchText(url: url, session: session) else { continue }
            let parsed = Self.parseBridgeLines(text, isCustom: false)
            if !parsed.isEmpty { merged.append(contentsOf: parsed); sourcesHit.append(mirror.name) }
        }
        if let moat = await fetchMoatBuiltin(session: session), !moat.isEmpty {
            merged.append(contentsOf: moat); sourcesHit.append("Tor Moat")
        }
        guard !merged.isEmpty else {
            lastStatusMessage = "Сеть недоступна — оставлена локальная база (\(bridges.count))."
            Haptics.warning(); return
        }

        let customs = bridges.filter(\.isCustom)
        let prevMap = Dictionary(bridges.map { ($0.rawLine, $0) }, uniquingKeysWith: { a, _ in a })
        var dedup = Set<String>()
        var nextList: [TorBridge] = []
        for c in customs where dedup.insert(c.rawLine).inserted { nextList.append(c) }
        for var b in merged where dedup.insert(b.rawLine).inserted {
            if let prev = prevMap[b.rawLine] {
                b.isSelected = prev.isSelected; b.latencyMs = prev.latencyMs
                b.lastStatus = prev.lastStatus; b.lastTestedAt = prev.lastTestedAt
                b.workedOnWifi = prev.workedOnWifi; b.workedOnCellular = prev.workedOnCellular
            }
            nextList.append(b)
            if nextList.count >= 120 { break }
        }
        if !nextList.contains(where: \.isSelected) {
            var c = 0
            for i in nextList.indices where nextList[i].transport == .obfs4 && c < 3 { nextList[i].isSelected = true; c += 1 }
        }
        bridges = nextList
        lastUpdatedAt = Date()
        lastSourceName = sourcesHit.first ?? "Сеть"
        lastStatusMessage = "Обновлено: \(bridges.count) мостов (\(sourcesHit.joined(separator: ", ")))"
        save(); Haptics.success()
    }

    private func fetchText(url: URL, session: URLSession) async -> String? {
        guard let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func fetchMoatBuiltin(session: URLSession) async -> [TorBridge]? {
        guard let (data, resp) = try? await session.data(from: moatBuiltinURL),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: [String]] else { return nil }
        var lines: [String] = []
        for key in ["obfs4", "webtunnel", "snowflake"] { if let list = json[key] { lines.append(contentsOf: list) } }
        return Self.parseBridgeLines(lines.joined(separator: "\n"), isCustom: false)
    }

    // MARK: - Fast Auto Pre-Flight Selector

    func quickSelectReachableBridges(limit: Int = 16, pick: Int = 5) async -> [TorBridge] {
        // Reuse recent verified results (under 5 min) without delaying reconnect
        let freshCutoff = Date().addingTimeInterval(-300)
        let recentlyOnline = bridges.filter {
            $0.isEnabled && $0.lastStatus == .online && ($0.lastTestedAt ?? .distantPast) > freshCutoff
        }.sorted { ($0.latencyMs ?? 9999) < ($1.latencyMs ?? 9999) }
        if recentlyOnline.count >= 3 {
            return Array(recentlyOnline.prefix(pick))
        }

        let orderedCandidates = bridges.filter { $0.isEnabled && $0.transport != .snowflake }.sorted { a, b in
            let rank: (TorBridge) -> Int = { x in
                if x.isCustom { return 0 }
                if x.transport == .obfs4 { return 1 }
                if x.transport == .webtunnel { return 2 }
                return 3
            }
            let ra = rank(a), rb = rank(b)
            return ra != rb ? ra < rb : (a.latencyMs ?? 9999) < (b.latencyMs ?? 9999)
        }
        let sample = Array(orderedCandidates.prefix(limit))
        guard !sample.isEmpty else { return [] }

        var liveResults: [(UUID, Int)] = []
        await withTaskGroup(of: (UUID, Int?).self) { group in
            for b in sample {
                let id = b.id
                let bridgeCopy = b
                group.addTask { (id, await Self.measureBridgeLatency(bridgeCopy, timeout: 2.0)) }
            }
            for await (id, rtt) in group {
                if let idx = bridges.firstIndex(where: { $0.id == id }) {
                    bridges[idx].latencyMs = rtt
                    bridges[idx].lastTestedAt = Date()
                    bridges[idx].lastStatus = rtt != nil ? .online : .offline
                }
                if let rtt { liveResults.append((id, rtt)) }
            }
        }
        liveResults.sort { $0.1 < $1.1 }
        let pickedIDs = Set(liveResults.prefix(pick).map(\.0))
        if !pickedIDs.isEmpty {
            for idx in bridges.indices {
                bridges[idx].isSelected = pickedIDs.contains(bridges[idx].id)
            }
            save()
            return bridges.filter { pickedIDs.contains($0.id) }.sorted { ($0.latencyMs ?? 9999) < ($1.latencyMs ?? 9999) }
        }
        save()
        return []
    }

    // MARK: - Concurrent TCP / HTTPS Ping Test

    func testBridges(filter: BridgeTransport = .all, limit: Int = 25, autoSelectBest: Bool = false) async {
        guard !isTesting else { return }
        let candidates = Array(bridges.filter { b in
            switch filter { case .all: return true; case .custom: return b.isCustom; default: return b.transport == filter }
        }.prefix(limit))
        guard !candidates.isEmpty else { return }
        isTesting = true; testProgress = 0
        lastStatusMessage = "Тестируем \(candidates.count) мостов…"
        let ids = Set(candidates.map(\.id))
        for idx in bridges.indices where ids.contains(bridges[idx].id) { bridges[idx].lastStatus = .testing }

        let total = Double(candidates.count); var done = 0.0
        await withTaskGroup(of: (UUID, Int?).self) { group in
            var it = candidates.makeIterator()
            func next() {
                if let b = it.next() {
                    let id = b.id
                    let copy = b
                    group.addTask { (id, await Self.measureBridgeLatency(copy, timeout: 2.8)) }
                }
            }
            for _ in 0..<min(8, candidates.count) { next() }
            for await (id, rtt) in group {
                done += 1; testProgress = done / total
                if let idx = bridges.firstIndex(where: { $0.id == id }) {
                    bridges[idx].latencyMs = rtt; bridges[idx].lastTestedAt = Date()
                    bridges[idx].lastStatus = rtt != nil ? .online : .offline
                }
                next()
            }
        }
        bridges.sort { a, b in
            let r: (TorBridge) -> Int = { $0.isSelected ? 0 : ($0.lastStatus == .online ? 1 : ($0.lastStatus == .offline ? 3 : 2)) }
            let ra = r(a), rb = r(b)
            return ra != rb ? ra < rb : (a.latencyMs ?? 99_999) < (b.latencyMs ?? 99_999)
        }
        let online = bridges.filter { $0.lastStatus == .online }.sorted { ($0.latencyMs ?? 99_999) < ($1.latencyMs ?? 99_999) }
        if autoSelectBest, !online.isEmpty {
            let best = Set(online.prefix(5).map(\.id))
            for idx in bridges.indices { bridges[idx].isSelected = best.contains(bridges[idx].id) }
            lastStatusMessage = "Выбраны лучшие \(best.count) мостов (лучший: \(online.first?.latencyMs ?? 0) мс)"
            Haptics.success()
        } else if let fastest = online.first?.latencyMs {
            lastStatusMessage = "Онлайн: \(online.count)/\(candidates.count) • Лучший: \(fastest) мс"
            Haptics.light()
        } else {
            lastStatusMessage = "Доступных мостов не найдено — попробуйте VPN или Snowflake."
            Haptics.warning()
        }
        isTesting = false; save()
    }

    static func measureBridgeLatency(_ bridge: TorBridge, timeout: TimeInterval) async -> Int? {
        if bridge.transport == .webtunnel,
           let urlToken = bridge.rawLine.split(separator: " ").first(where: { $0.lowercased().hasPrefix("url=") }),
           let rawURL = urlToken.split(separator: "=", maxSplits: 1).last,
           let url = URL(string: String(rawURL)) {
            return await measureWebTunnelHTTPS(url: url, timeout: timeout)
        }
        return await measureTCPLatency(host: bridge.testHost, port: bridge.testPort, timeout: timeout)
    }

    private static func measureWebTunnelHTTPS(url: URL, timeout: TimeInterval) async -> Int? {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }
        let start = CFAbsoluteTimeGetCurrent()
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        do {
            let (_, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return nil }
            // WebTunnel returns 404/400/405/426 on plain GET when healthy; reject 5xx (502/503/504)
            guard http.statusCode < 500 else { return nil }
            return max(1, Int(((CFAbsoluteTimeGetCurrent() - start) * 1000.0).rounded()))
        } catch {
            return nil
        }
    }

    static func measureTCPLatency(host: String, port: UInt16, timeout: TimeInterval) async -> Int? {
        await withCheckedContinuation { continuation in
            guard let nwPort = NWEndpoint.Port(rawValue: port) else { continuation.resume(returning: nil); return }
            let connection = NWConnection(to: NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: nwPort), using: .tcp)
            let start = CFAbsoluteTimeGetCurrent()
            let queue = DispatchQueue(label: "darkonion.bridge.ping.\(UUID().uuidString)")
            final class OnceState: @unchecked Sendable {
                private let lock = NSLock(); private var resumed = false
                func claim() -> Bool { lock.lock(); defer { lock.unlock() }; guard !resumed else { return false }; resumed = true; return true }
            }
            let once = OnceState()
            @Sendable func finish(_ value: Int?) { guard once.claim() else { return }; connection.cancel(); continuation.resume(returning: value) }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(max(1, Int(((CFAbsoluteTimeGetCurrent() - start) * 1000.0).rounded())))
                case .failed, .cancelled: finish(nil)
                default: break
                }
            }
            queue.asyncAfter(deadline: .now() + timeout) { finish(nil) }
            connection.start(queue: queue)
        }
    }
}
