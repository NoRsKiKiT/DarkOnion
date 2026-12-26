import Foundation

/// Crash-proof multi-engine translation service for both On-Photo OCR overlays
/// and live in-page webpage + image auto-translation (works on iOS 17–27 without
/// Apple TranslationSession fatalError crashes or missing language pack errors).
actor LiveTranslationService {
    static let shared = LiveTranslationService()

    private var cache: [String: String] = [:]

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

        // Group into safe batches separated by a stable newline delimiter
        let session = await makeSession(useTor: useTor)
        let batchSize = 18
        var start = 0
        while start < pendingTexts.count {
            let end = min(pendingTexts.count, start + batchSize)
            let chunk = Array(pendingTexts[start..<end])
            let chunkIndices = Array(pendingIndices[start..<end])
            let marker = "\n[[[DO_SEP]]]\n"
            let joined = chunk.joined(separator: marker)

            var translatedParts: [String]?
            if let gResult = await fetchGoogleTranslate(text: joined, target: target, session: session) {
                let parts = gResult.components(separatedBy: "[[[DO_SEP]]]")
                if parts.count == chunk.count {
                    translatedParts = parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
            }

            if let parts = translatedParts {
                for (offset, part) in parts.enumerated() where !part.isEmpty {
                    let orig = chunk[offset]
                    cache["\(target)|\(orig)"] = part
                    output[chunkIndices[offset]] = part
                }
            } else {
                // Safe per-item fallback (Google single, then MyMemory)
                for (offset, orig) in chunk.enumerated() {
                    var single = await fetchGoogleTranslate(text: orig, target: target, session: session)
                    if single == nil {
                        single = await fetchMyMemory(text: orig, target: target, session: session)
                    }
                    if let single {
                        let clean = single.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty {
                            cache["\(target)|\(orig)"] = clean
                            output[chunkIndices[offset]] = clean
                        }
                    }
                }
            }

            start = end
        }
        return output
    }

    private func shouldTranslate(_ text: String, target: String) -> Bool {
        // Must contain at least one letter (skip pure numbers, symbols, punctuation)
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard letters.count >= 2 else { return false }
        if target == "ru" {
            // Skip if text is already predominantly Cyrillic
            let cyr = letters.filter { (0x0400...0x04FF).contains($0.value) }.count
            if Double(cyr) / Double(max(1, letters.count)) > 0.72 { return false }
        }
        return true
    }

    private func makeSession(useTor: Bool) async -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 14
        if useTor {
            let proxy = await MainActor.run { TorManager.shared.activeProxyConfiguration }
            if let proxy {
                cfg.proxyConfigurations = [proxy]
            }
        }
        return URLSession(configuration: cfg)
    }

    private func fetchGoogleTranslate(text: String, target: String, session: URLSession) async -> String? {
        guard var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single") else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: target),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let root = try JSONSerialization.jsonObject(with: data) as? [Any],
                  let sentences = root.first as? [Any] else { return nil }
            var acc = ""
            for s in sentences {
                if let pair = s as? [Any], let seg = pair.first as? String {
                    acc += seg
                }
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
