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

    private let storageKey = "DarkOnion.Bridges.v1"
    private let updatedAtKey = "DarkOnion.Bridges.UpdatedAt"
    private let sourceNameKey = "DarkOnion.Bridges.SourceName"

    private let defaultMirrors: [(name: String, url: String)] = [
        ("GitLab RU Top-100", "https://gitlab.com/igareck/vpn-configs-for-russia/-/raw/main/TOR-BRIDGES/TOR_BRIDGES_TOP100.txt"),
        ("GitLab RU obfs4", "https://gitlab.com/igareck/vpn-configs-for-russia/-/raw/main/TOR-BRIDGES/TOR_BRIDGES_OBFS4.txt"),
        ("GitLab RU WebTunnel", "https://gitlab.com/igareck/vpn-configs-for-russia/-/raw/main/TOR-BRIDGES/TOR_BRIDGES_WEBTUNNEL.txt"),
        ("GitHub RU Top-100", "https://raw.githubusercontent.com/igareck/vpn-configs-for-russia/main/TOR-BRIDGES/TOR_BRIDGES_TOP100.txt"),
        ("GitHub RU obfs4", "https://raw.githubusercontent.com/igareck/vpn-configs-for-russia/main/TOR-BRIDGES/TOR_BRIDGES_OBFS4.txt"),
        ("GitHub RU WebTunnel", "https://raw.githubusercontent.com/igareck/vpn-configs-for-russia/main/TOR-BRIDGES/TOR_BRIDGES_WEBTUNNEL.txt")
    ]

    private let moatBuiltinURL = URL(string: "https://bridges.torproject.org/moat/circumvention/builtin")!

    private init() {
        load()
        if bridges.isEmpty {
            seedFromBundle()
        }
    }

    // MARK: - Persistence

    private func load() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([TorBridge].self, from: data),
           !decoded.isEmpty {
            bridges = decoded
        }
        lastUpdatedAt = UserDefaults.standard.object(forKey: updatedAtKey) as? Date
        if let source = UserDefaults.standard.string(forKey: sourceNameKey), !source.isEmpty {
            lastSourceName = source
        }
    }

    func save() {
        if let data = try? JSONEncoder().encode(bridges) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
        UserDefaults.standard.set(lastUpdatedAt, forKey: updatedAtKey)
        UserDefaults.standard.set(lastSourceName, forKey: sourceNameKey)
    }

    func seedFromBundle() {
        guard let url = Bundle.main.url(forResource: "bridges_ru", withExtension: "txt"),
              let content = try? String(contentsOf: url, encoding: .utf8) else {
            return
        }
        let parsed = Self.parseBridgeLines(content, isCustom: false)
        if !parsed.isEmpty {
            bridges = parsed
            // Pre-select first 3 obfs4 bridges for immediate out-of-the-box readiness
            var selectedCount = 0
            for idx in bridges.indices {
                if bridges[idx].transport == .obfs4 && selectedCount < 3 {
                    bridges[idx].isSelected = true
                    selectedCount += 1
                }
            }
            lastSourceName = "Встроенная база РФ"
            save()
        }
    }

    // MARK: - Parsing (handles obfs4, webtunnel with url= real host, snowflake, vanilla)

    static func parseBridgeLines(_ rawText: String, isCustom: Bool) -> [TorBridge] {
        var result: [TorBridge] = []
        var seen = Set<String>()

        for raw in rawText.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix("//") else { continue }
            if line.lowercased().hasPrefix("bridge ") {
                line = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces)
            }
            guard !seen.contains(line) else { continue }
            seen.insert(line)

            guard let bridge = buildBridge(from: line, isCustom: isCustom) else { continue }
            result.append(bridge)
        }
        return result
    }

    private static func buildBridge(from line: String, isCustom: Bool) -> TorBridge? {
        let tokens = line.split(separator: " ").map(String.init)
        guard tokens.count >= 2 else { return nil }

        let firstLower = tokens[0].lowercased()
        let transport: BridgeTransport
        let addressToken: String

        switch firstLower {
        case "obfs4":
            transport = .obfs4
            addressToken = tokens[1]
        case "webtunnel":
            transport = .webtunnel
            addressToken = tokens[1]
        case "snowflake":
            transport = .snowflake
            addressToken = tokens[1]
        case "meek_lite", "meek":
            transport = .vanilla
            addressToken = tokens[1]
        default:
            transport = .vanilla
            addressToken = tokens[0]
        }

        // For webtunnel lines, the IP address is often placeholder [2001:db8:...]; test the real url= host instead!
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

        return TorBridge(
            rawLine: line,
            transport: transport,
            displayAddress: displayAddress,
            testHost: testHost,
            testPort: testPort,
            isCustom: isCustom
        )
    }

    private static func splitHostPort(_ token: String) -> (String, UInt16) {
        if token.hasPrefix("["), let closeIdx = token.firstIndex(of: "]") {
            let host = String(token[token.index(after: token.startIndex)..<closeIdx])
            let after = token[token.index(after: closeIdx)...]
            if after.hasPrefix(":"), let port = UInt16(after.dropFirst()) {
                return (host, port)
            }
            return (host, 443)
        }
        guard let lastColon = token.lastIndex(of: ":") else { return ("", 0) }
        let host = String(token[..<lastColon])
        let portStr = String(token[token.index(after: lastColon)...])
        guard let port = UInt16(portStr) else { return ("", 0) }
        return (host, port)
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
        if added > 0 {
            save()
            Haptics.success()
        }
        return added
    }

    func toggleSelection(for bridge: TorBridge) {
        guard let idx = bridges.firstIndex(where: { $0.id == bridge.id }) else { return }
        bridges[idx].isSelected.toggle()
        save()
        Haptics.selection()
    }

    func selectOnly(_ bridge: TorBridge) {
        for idx in bridges.indices {
            bridges[idx].isSelected = (bridges[idx].id == bridge.id)
        }
        save()
        Haptics.success()
    }

    func delete(bridge: TorBridge) {
        bridges.removeAll { $0.id == bridge.id }
        save()
    }

    func selectedBridges() -> [TorBridge] {
        let picked = bridges.filter { $0.isSelected && $0.isEnabled }
        if !picked.isEmpty { return picked }
        let online = bridges.filter { $0.lastStatus == .online && $0.isEnabled }
            .sorted { ($0.latencyMs ?? 9999) < ($1.latencyMs ?? 9999) }
        if !online.isEmpty { return Array(online.prefix(3)) }
        let preferObfs4 = AppSettings.shared.preferObfs4OverWebTunnel
        let filtered = bridges.filter { $0.isEnabled && $0.transport == (preferObfs4 ? .obfs4 : .webtunnel) }
        return Array((filtered.isEmpty ? bridges : filtered).prefix(3))
    }

    func exportText() -> String {
        bridges.map(\.rawLine).joined(separator: "\n")
    }

    // MARK: - Network Auto-Updater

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

        // 1. User's custom feed URL first if provided
        let customTrimmed = (customURLString ?? AppSettings.shared.bridgeFeedURL).trimmingCharacters(in: .whitespacesAndNewlines)
        if !customTrimmed.isEmpty, let customURL = URL(string: customTrimmed), let scheme = customURL.scheme?.lowercased(), scheme == "https" || scheme == "http" {
            if let text = await fetchText(url: customURL, session: session) {
                let parsed = Self.parseBridgeLines(text, isCustom: true)
                if !parsed.isEmpty {
                    merged.append(contentsOf: parsed)
                    sourcesHit.append("Свой URL")
                }
            }
        }

        // 2. Resilient mirrors (GitLab works well from RU, then GitHub RAW fallback)
        for mirror in defaultMirrors {
            guard let url = URL(string: mirror.url) else { continue }
            // Avoid duplicating identical transport families once we already gathered enough from GitLab
            if sourcesHit.contains(where: { $0.hasPrefix("GitLab") }) && mirror.name.hasPrefix("GitHub") {
                continue
            }
            if let text = await fetchText(url: url, session: session) {
                let parsed = Self.parseBridgeLines(text, isCustom: false)
                if !parsed.isEmpty {
                    merged.append(contentsOf: parsed)
                    sourcesHit.append(mirror.name)
                }
            }
        }

        // 3. Official Tor Project Moat built-in JSON fallback
        if let moatBridges = await fetchMoatBuiltin(session: session), !moatBridges.isEmpty {
            merged.append(contentsOf: moatBridges)
            sourcesHit.append("Tor Moat")
        }

        guard !merged.isEmpty else {
            lastStatusMessage = "Не удалось обновить по сети — оставлена локальная база (\(bridges.count))."
            Haptics.warning()
            return
        }

        // Preserve user's custom bridges and prior selection/latency stats
        let customs = bridges.filter(\.isCustom)
        let previousByLine = Dictionary(bridges.map { ($0.rawLine, $0) }, uniquingKeysWith: { a, _ in a })

        var dedup = Set<String>()
        var nextList: [TorBridge] = []

        for c in customs where dedup.insert(c.rawLine).inserted {
            nextList.append(c)
        }
        for var b in merged where dedup.insert(b.rawLine).inserted {
            if let prev = previousByLine[b.rawLine] {
                b.isSelected = prev.isSelected
                b.latencyMs = prev.latencyMs
                b.lastStatus = prev.lastStatus
                b.lastTestedAt = prev.lastTestedAt
            }
            nextList.append(b)
            if nextList.count >= 120 { break }
        }

        if !nextList.contains(where: \.isSelected) {
            var count = 0
            for i in nextList.indices where nextList[i].transport == .obfs4 && count < 3 {
                nextList[i].isSelected = true
                count += 1
            }
        }

        bridges = nextList
        lastUpdatedAt = Date()
        lastSourceName = sourcesHit.first ?? "Сеть"
        lastStatusMessage = "Обновлено: \(bridges.count) мостов (\(sourcesHit.joined(separator: ", ")))"
        save()
        Haptics.success()
    }

    private func fetchText(url: URL, session: URLSession) async -> String? {
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private func fetchMoatBuiltin(session: URLSession) async -> [TorBridge]? {
        do {
            let (data, response) = try await session.data(from: moatBuiltinURL)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: [String]] else {
                return nil
            }
            var lines: [String] = []
            for key in ["obfs4", "webtunnel", "snowflake"] {
                if let list = json[key] { lines.append(contentsOf: list) }
            }
            return Self.parseBridgeLines(lines.joined(separator: "\n"), isCustom: false)
        } catch {
            return nil
        }
    }

    // MARK: - Concurrent Real TCP Ping Test & Auto-Best Selector

    func testBridges(filter: BridgeTransport = .all, limit: Int = 25, autoSelectBest: Bool = false) async {
        guard !isTesting else { return }
        let candidates: [TorBridge] = bridges.filter { b in
            switch filter {
            case .all: return true
            case .custom: return b.isCustom
            default: return b.transport == filter
            }
        }.prefix(limit).map { $0 }

        guard !candidates.isEmpty else { return }
        isTesting = true
        testProgress = 0
        lastStatusMessage = "Тестируем \(candidates.count) мостов…"

        let candidateIDs = Set(candidates.map(\.id))
        for idx in bridges.indices where candidateIDs.contains(bridges[idx].id) {
            bridges[idx].lastStatus = .testing
        }

        let total = Double(candidates.count)
        var completed = 0.0

        await withTaskGroup(of: (UUID, Int?).self) { group in
            let maxConcurrency = 8
            var iterator = candidates.makeIterator()

            func enqueueNext() {
                if let next = iterator.next() {
                    let host = next.testHost
                    let port = next.testPort
                    let id = next.id
                    group.addTask {
                        let rtt = await Self.measureTCPLatency(host: host, port: port, timeout: 2.8)
                        return (id, rtt)
                    }
                }
            }

            for _ in 0..<min(maxConcurrency, candidates.count) {
                enqueueNext()
            }

            for await (id, rtt) in group {
                completed += 1
                testProgress = completed / total
                if let idx = bridges.firstIndex(where: { $0.id == id }) {
                    bridges[idx].latencyMs = rtt
                    bridges[idx].lastTestedAt = Date()
                    bridges[idx].lastStatus = rtt != nil ? .online : .offline
                }
                enqueueNext()
            }
        }

        // Sort: online fastest first, then untested, then offline
        bridges.sort { lhs, rhs in
            let rank: (TorBridge) -> Int = { b in
                if b.isSelected { return 0 }
                switch b.lastStatus {
                case .online: return 1
                case .untested, .testing: return 2
                case .offline: return 3
                }
            }
            let rL = rank(lhs), rR = rank(rhs)
            if rL != rR { return rL < rR }
            return (lhs.latencyMs ?? 99_999) < (rhs.latencyMs ?? 99_999)
        }

        let onlineSorted = bridges.filter { $0.lastStatus == .online }
            .sorted { ($0.latencyMs ?? 99_999) < ($1.latencyMs ?? 99_999) }

        if autoSelectBest, !onlineSorted.isEmpty {
            let bestIDs = Set(onlineSorted.prefix(3).map(\.id))
            for idx in bridges.indices {
                bridges[idx].isSelected = bestIDs.contains(bridges[idx].id)
            }
            let fastest = onlineSorted.first?.latencyMs ?? 0
            lastStatusMessage = "Выбраны лучшие \(bestIDs.count) моста (лучший: \(fastest) мс)"
            Haptics.success()
        } else if let fastest = onlineSorted.first?.latencyMs {
            lastStatusMessage = "Онлайн: \(onlineSorted.count) из \(candidates.count) • Лучший: \(fastest) мс"
            Haptics.light()
        } else {
            lastStatusMessage = "Не найдено доступных мостов — попробуйте VPN или Snowflake."
            Haptics.warning()
        }

        isTesting = false
        save()
    }

    static func measureTCPLatency(host: String, port: UInt16, timeout: TimeInterval) async -> Int? {
        await withCheckedContinuation { continuation in
            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                continuation.resume(returning: nil)
                return
            }
            let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: nwPort)
            let connection = NWConnection(to: endpoint, using: .tcp)
            let start = CFAbsoluteTimeGetCurrent()
            let queue = DispatchQueue(label: "darkonion.bridge.ping.\(UUID().uuidString)")
            final class OnceState: @unchecked Sendable {
                private let lock = NSLock()
                private var resumed = false
                func claim() -> Bool {
                    lock.lock()
                    defer { lock.unlock() }
                    guard !resumed else { return false }
                    resumed = true
                    return true
                }
            }
            let once = OnceState()

            @Sendable func finish(_ value: Int?) {
                guard once.claim() else { return }
                connection.cancel()
                continuation.resume(returning: value)
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let ms = Int(((CFAbsoluteTimeGetCurrent() - start) * 1000.0).rounded())
                    finish(max(1, ms))
                case .failed, .cancelled:
                    finish(nil)
                default:
                    break
                }
            }

            queue.asyncAfter(deadline: .now() + timeout) {
                finish(nil)
            }
            connection.start(queue: queue)
        }
    }
}
