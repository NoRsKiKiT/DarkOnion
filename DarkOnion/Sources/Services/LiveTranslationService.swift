import Foundation

/// High-speed Chrome-protocol batch translator (`translate_a/t?client=dict-chrome-ex`):
/// maps every input string 1-to-1 as a JSON array with zero delimiter mangling,
/// keep-alive HTTP/2 sessions, and parallel chunk workers for instant Safari-like translation.
actor LiveTranslationService {
    static let shared = LiveTranslationService()

    private var cache: [String: String] = [:]
    private let directSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6.0
        cfg.timeoutIntervalForResource = 10.0
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()
    private var cachedTorGen: UUID?
    private var cachedTorSession: URLSession?

    func translateBatch(_ texts: [String], target: String = "ru", useTor: Bool = false) async -> [String] {
        guard !texts.isEmpty else { return [] }
        var output = texts
        var pendingIndices: [Int] = []
        var pendingTexts: [String] = []

        for (i, raw) in texts.enumerated() {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, shouldTranslate(trimmed, target: target) else { continue }
            let key = "\(target)|\(trimmed)"
            if let hit = cache[key] {
                output[i] = hit
            } else {
                pendingIndices.append(i)
                pendingTexts.append(trimmed)
            }
        }

        guard !pendingTexts.isEmpty else { return output }

        let session = await activeSession(useTor: useTor)
        let chunks = Self.buildChunks(indices: pendingIndices, texts: pendingTexts, maxItems: 42, maxChars: 4200)
        let maxConcurrent = useTor ? 2 : 5

        await withTaskGroup(of: [(Int, String, String)].self) { group in
            var iterator = chunks.makeIterator()

            func launchNext() {
                guard let chunk = iterator.next() else { return }
                group.addTask {
                    await self.translateChunk(chunk, target: target, session: session)
                }
            }

            for _ in 0..<min(maxConcurrent, chunks.count) {
                launchNext()
            }

            for await resolved in group {
                for (index, orig, translated) in resolved {
                    cache["\(target)|\(orig)"] = translated
                    output[index] = translated
                }
                launchNext()
            }
        }

        if cache.count > 6000 {
            cache.removeAll(keepingCapacity: true)
        }
        return output
    }

    private struct TextChunk: Sendable {
        let indices: [Int]
        let texts: [String]
    }

    private static func buildChunks(indices: [Int], texts: [String], maxItems: Int, maxChars: Int) -> [TextChunk] {
        var result: [TextChunk] = []
        var curIdx: [Int] = []
        var curTxt: [String] = []
        var curLen = 0
        for (idx, txt) in zip(indices, texts) {
            let addLen = txt.utf8.count + 4
            if !curTxt.isEmpty && (curTxt.count >= maxItems || curLen + addLen > maxChars) {
                result.append(TextChunk(indices: curIdx, texts: curTxt))
                curIdx = []
                curTxt = []
                curLen = 0
            }
            curIdx.append(idx)
            curTxt.append(txt)
            curLen += addLen
        }
        if !curTxt.isEmpty {
            result.append(TextChunk(indices: curIdx, texts: curTxt))
        }
        return result
    }

    private func translateChunk(_ chunk: TextChunk, target: String, session: URLSession) async -> [(Int, String, String)] {
        // Primary: Chrome-ex exact JSON array endpoint (zero delimiter corruption!)
        if let arr = await fetchChromeExBatch(texts: chunk.texts, target: target, session: session),
           arr.count == chunk.texts.count {
            var out: [(Int, String, String)] = []
            out.reserveCapacity(chunk.texts.count)
            for i in 0..<chunk.texts.count {
                let clean = arr[i].trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    out.append((chunk.indices[i], chunk.texts[i], clean))
                }
            }
            return out
        }

        // Secondary fallback: gtx single-string per item
        var fallback: [(Int, String, String)] = []
        for i in 0..<chunk.texts.count {
            let orig = chunk.texts[i]
            var single = await fetchGoogleGtxSingle(text: orig, target: target, session: session)
            if single == nil {
                single = await fetchMyMemory(text: orig, target: target, session: session)
            }
            if let single {
                let clean = single.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    fallback.append((chunk.indices[i], orig, clean))
                }
            }
        }
        return fallback
    }

    private func shouldTranslate(_ text: String, target: String) -> Bool {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard letters.count >= 2 else { return false }
        if target == "ru" {
            let cyr = letters.filter { (0x0400...0x04FF).contains($0.value) }.count
            if Double(cyr) / Double(max(1, letters.count)) > 0.72 { return false }
        }
        return true
    }

    private func activeSession(useTor: Bool) async -> URLSession {
        guard useTor else { return directSession }
        let (gen, proxy) = await MainActor.run {
            (TorManager.shared.proxyGeneration, TorManager.shared.activeProxyConfiguration)
        }
        guard let proxy else { return directSession }
        if cachedTorGen == gen, let existing = cachedTorSession {
            return existing
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 14
        cfg.timeoutIntervalForResource = 22
        cfg.httpMaximumConnectionsPerHost = 4
        cfg.proxyConfigurations = [proxy]
        let created = URLSession(configuration: cfg)
        cachedTorGen = gen
        cachedTorSession = created
        return created
    }

    private func fetchChromeExBatch(texts: [String], target: String, session: URLSession) async -> [String]? {
        guard let url = URL(string: "https://translate.googleapis.com/translate_a/t?client=dict-chrome-ex&sl=auto&tl=\(target)") else {
            return nil
        }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        var bodyParts: [String] = []
        bodyParts.reserveCapacity(texts.count)
        for t in texts {
            guard let enc = t.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
            bodyParts.append("q=\(enc)")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        req.httpBody = Data(bodyParts.joined(separator: "&").utf8)

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let raw = try JSONSerialization.jsonObject(with: data) as? [Any] else { return nil }
            var results: [String] = []
            results.reserveCapacity(raw.count)
            for elem in raw {
                if let pair = elem as? [Any], let first = pair.first as? String {
                    results.append(first)
                } else if let str = elem as? String {
                    results.append(str)
                } else {
                    results.append("")
                }
            }
            return results
        } catch {
            return nil
        }
    }

    private func fetchGoogleGtxSingle(text: String, target: String, session: URLSession) async -> String? {
        guard let url = URL(string: "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=\(target)&dt=t") else {
            return nil
        }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data("q=\(encoded)".utf8)
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let root = try JSONSerialization.jsonObject(with: data) as? [Any],
                  let sentences = root.first as? [Any] else { return nil }
            var acc = ""
            for s in sentences {
                if let pair = s as? [Any], let seg = pair.first as? String { acc += seg }
            }
            return acc.isEmpty ? nil : acc
        } catch {
            return nil
        }
    }

    private func fetchMyMemory(text: String, target: String, session: URLSession) async -> String? {
        guard text.count <= 450,
              var comps = URLComponents(string: "https://api.mymemory.translated.net/get") else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "langpair", value: "autodetect|\(target)")
        ]
        guard let url = comps.url else { return nil }
        do {
            let (data, resp) = try await session.data(from: url)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rd = json["responseData"] as? [String: Any],
                  let t = rd["translatedText"] as? String else { return nil }
            return t
        } catch {
            return nil
        }
    }
}
