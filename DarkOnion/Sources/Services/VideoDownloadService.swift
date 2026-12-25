import Foundation
import Combine
import Photos
import WebKit

enum VideoSaveDestination: String, CaseIterable, Identifiable {
    case photos
    case files
    var id: String { rawValue }
    var title: String {
        switch self {
        case .photos: return L10n.t("В Фото", "Photos")
        case .files: return L10n.t("В Файлы", "Files")
        }
    }
    var systemImage: String {
        switch self {
        case .photos: return "photo.on.rectangle"
        case .files: return "folder"
        }
    }
}

struct HLSQualityVariant: Identifiable, Equatable {
    let id: String
    let label: String
    let resolution: String
    let bandwidth: Int
    let pixels: Int
    let url: URL

    var bitrateText: String {
        guard bandwidth > 0 else { return "" }
        let mbps = Double(bandwidth) / 1_000_000.0
        return mbps >= 1.0 ? String(format: "%.1f Мбит/с", mbps) : "\(bandwidth / 1000) кбит/с"
    }
}

@MainActor
final class VideoDownloadService: NSObject, ObservableObject {
    static let shared = VideoDownloadService()

    @Published var activeVideoIDs: Set<String> = []
    @Published var progressByID: [String: Double] = [:]
    @Published var statusByID: [String: String] = [:]

    private var activeTasks: [String: Task<Void, Never>] = [:]

    private override init() {
        super.init()
    }

    func fetchHLSVariants(
        from playlistURL: URL,
        referer: String?,
        cookieHeader: String?,
        userAgent: String?,
        useTorProxy: Bool
    ) async -> (variants: [HLSQualityVariant], isDRM: Bool) {
        let session = makeSession(useTorProxy: useTorProxy)
        defer { session.invalidateAndCancel() }
        var req = URLRequest(url: playlistURL)
        req.timeoutInterval = 20
        if let referer, !referer.isEmpty { req.setValue(referer, forHTTPHeaderField: "Referer") }
        if let cookieHeader, !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        if let userAgent, !userAgent.isEmpty { req.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let text = String(data: data, encoding: .utf8) else {
            return ([], false)
        }
        if text.contains("#EXT-X-KEY") && !text.contains("METHOD=NONE") {
            return ([], true)
        }
        guard text.contains("#EXT-X-STREAM-INF") else {
            return ([HLSQualityVariant(id: playlistURL.absoluteString, label: L10n.t("Исходное качество", "Original Quality"), resolution: "", bandwidth: 0, pixels: 0, url: playlistURL)], false)
        }
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        var parsed: [HLSQualityVariant] = []
        for idx in 0..<lines.count where lines[idx].hasPrefix("#EXT-X-STREAM-INF") {
            var bw = 0
            if let range = lines[idx].range(of: "BANDWIDTH=") {
                bw = Int(lines[idx][range.upperBound...].prefix { $0.isNumber }) ?? 0
            }
            var resText = ""
            var pixels = 0
            var heightLabel = ""
            if let rRange = lines[idx].range(of: "RESOLUTION=") {
                let token = String(lines[idx][rRange.upperBound...].prefix { $0.isNumber || $0 == "x" || $0 == "X" })
                let dims = token.lowercased().split(separator: "x")
                if dims.count == 2, let w = Int(dims[0]), let h = Int(dims[1]) {
                    pixels = w * h
                    resText = "\(w)×\(h)"
                    heightLabel = "\(h)p"
                }
            }
            if idx + 1 < lines.count, !lines[idx + 1].isEmpty, !lines[idx + 1].hasPrefix("#"),
               let variantURL = URL(string: lines[idx + 1], relativeTo: playlistURL)?.absoluteURL {
                let lbl = heightLabel.isEmpty ? (bw > 0 ? "\(bw / 1000)k" : "Stream") : heightLabel
                parsed.append(HLSQualityVariant(
                    id: variantURL.absoluteString,
                    label: lbl,
                    resolution: resText,
                    bandwidth: bw,
                    pixels: pixels,
                    url: variantURL
                ))
            }
        }
        parsed.sort {
            if $0.pixels != $1.pixels { return $0.pixels > $1.pixels }
            return $0.bandwidth > $1.bandwidth
        }
        if let first = parsed.first {
            parsed[0] = HLSQualityVariant(
                id: first.id,
                label: "\(L10n.t("Оригинал", "Original")) • \(first.label)",
                resolution: first.resolution,
                bandwidth: first.bandwidth,
                pixels: first.pixels,
                url: first.url
            )
        }
        return (parsed, false)
    }

    func download(
        video: DetectedVideoItem,
        overrideVariantURL: URL? = nil,
        destination: VideoSaveDestination = .photos,
        referer: String?,
        cookieHeader: String?,
        userAgent: String?,
        useTorProxy: Bool
    ) {
        let targetURL = overrideVariantURL ?? video.url
        guard !activeVideoIDs.contains(video.id), let url = targetURL else { return }

        activeVideoIDs.insert(video.id)
        progressByID[video.id] = 0.02
        statusByID[video.id] = L10n.t("Подготовка…", "Preparing…")

        let cleanTitle = sanitizeFilename(video.title.isEmpty ? "darkonion-video" : video.title)
        let ext = video.format.fileExtension
        let preferredName = "\(cleanTitle).\(ext)"
        let uniqueName = DownloadsManager.shared.uniqueFilename(preferred: preferredName)
        let isHLS = (video.format == .hls || url.pathExtension.lowercased() == "m3u8")

        // When saving to Photos, stage in a protected temp file so no duplicate stays in Files/Downloads.
        let stagingURL: URL
        let downloadID: UUID?
        if destination == .files {
            downloadID = DownloadsManager.shared.registerInProgress(filename: uniqueName, sourceURL: url.absoluteString)
            stagingURL = DownloadsManager.shared.downloadsDirectory.appendingPathComponent(uniqueName)
        } else {
            downloadID = nil
            stagingURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("do-vid-\(UUID().uuidString).\(ext)")
        }

        let task = Task {
            defer {
                activeVideoIDs.remove(video.id)
                activeTasks.removeValue(forKey: video.id)
            }

            do {
                let finalStageURL: URL
                let finalSize: Int64
                let resolvedFilename: String

                if isHLS {
                    let hlsSession = makeSession(useTorProxy: useTorProxy)
                    defer { hlsSession.invalidateAndCancel() }
                    let result = try await downloadHLS(
                        videoID: video.id,
                        downloadID: downloadID,
                        playlistURL: url,
                        stagingURL: stagingURL,
                        baseTitle: cleanTitle,
                        saveToFiles: destination == .files,
                        session: hlsSession,
                        referer: referer,
                        cookieHeader: cookieHeader,
                        userAgent: userAgent
                    )
                    finalStageURL = result.fileURL
                    finalSize = result.size
                    resolvedFilename = result.filename
                } else {
                    finalSize = try await downloadDirectNative(
                        videoID: video.id,
                        downloadID: downloadID,
                        url: url,
                        destination: stagingURL,
                        finalFilename: uniqueName,
                        useTorProxy: useTorProxy,
                        referer: referer,
                        cookieHeader: cookieHeader,
                        userAgent: userAgent
                    )
                    finalStageURL = stagingURL
                    resolvedFilename = uniqueName
                }

                try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: finalStageURL.path)
                progressByID[video.id] = 1.0

                if destination == .photos {
                    let lowerExt = finalStageURL.pathExtension.lowercased()
                    if lowerExt == "webm" {
                        let movedName = moveStagingToDownloads(from: finalStageURL, preferredName: resolvedFilename, sourceURL: url.absoluteString, size: finalSize)
                        statusByID[video.id] = L10n.t("В Файлах (WebM)", "In Files (WebM)")
                        BrowserStore.shared.showToast(
                            L10n.t("WebM сохранён в Файлы: \(movedName)", "WebM saved to Files: \(movedName)"),
                            symbol: "folder.fill",
                            style: .warning
                        )
                        return
                    }

                    statusByID[video.id] = L10n.t("Сохраняю в Фото…", "Saving to Photos…")
                    saveToPhotos(fileURL: finalStageURL) { [weak self] ok, msg in
                        guard let self else { return }
                        if ok {
                            // Remove protected temp copy immediately — zero duplicate left in Files!
                            try? FileManager.default.removeItem(at: finalStageURL)
                            self.statusByID[video.id] = L10n.t("В Фото", "In Photos")
                            BrowserStore.shared.showToast(msg, symbol: "photo.fill", style: .success)
                        } else if lowerExt == "ts" {
                            // Raw MPEG-TS container: preserve honestly in Files instead of losing downloaded bytes
                            let movedName = self.moveStagingToDownloads(from: finalStageURL, preferredName: resolvedFilename, sourceURL: url.absoluteString, size: finalSize)
                            self.statusByID[video.id] = L10n.t("В Файлах (.ts)", "In Files (.ts)")
                            BrowserStore.shared.showToast(
                                L10n.t("Сохранено в Файлы: \(movedName)", "Saved to Files: \(movedName)"),
                                symbol: "folder.fill",
                                style: .warning
                            )
                        } else {
                            try? FileManager.default.removeItem(at: finalStageURL)
                            self.statusByID[video.id] = msg
                            BrowserStore.shared.showToast(msg, symbol: "exclamationmark.triangle.fill", style: .warning)
                        }
                    }
                } else {
                    statusByID[video.id] = L10n.t("В Файлах", "In Files")
                    BrowserStore.shared.showToast(
                        L10n.t("Сохранено в Файлы: \(resolvedFilename)", "Saved to Files: \(resolvedFilename)"),
                        symbol: "folder.fill",
                        style: .success
                    )
                }
            } catch is CancellationError {
                try? FileManager.default.removeItem(at: stagingURL)
                statusByID[video.id] = L10n.t("Отменено", "Cancelled")
                if let downloadID {
                    DownloadsManager.shared.markFailed(id: downloadID, message: L10n.t("Отменено", "Cancelled"))
                }
            } catch {
                try? FileManager.default.removeItem(at: stagingURL)
                statusByID[video.id] = error.localizedDescription
                if let downloadID {
                    DownloadsManager.shared.markFailed(id: downloadID, message: error.localizedDescription)
                }
                BrowserStore.shared.showToast(
                    L10n.t("Ошибка загрузки видео", "Video download failed"),
                    symbol: "exclamationmark.triangle.fill",
                    style: .warning
                )
            }
        }
        activeTasks[video.id] = task
    }

    func cancel(videoID: String) {
        activeTasks[videoID]?.cancel()
        activeTasks.removeValue(forKey: videoID)
        activeVideoIDs.remove(videoID)
    }

    func saveToPhotos(fileURL: URL, completion: @escaping @MainActor (Bool, String) -> Void) {
        if fileURL.pathExtension.lowercased() == "webm" {
            completion(false, L10n.t("WebM сохранён в Файлы в оригинале (iOS Фото не принимает WebM).", "WebM kept in original quality in Files (iOS Photos doesn't import WebM)."))
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in
                    completion(false, L10n.t("Разрешите доступ к Фото в Настройках iOS", "Allow Photos access in iOS Settings"))
                }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
            }) { ok, err in
                Task { @MainActor in
                    completion(ok, ok ? L10n.t("Видео сохранено в Фото (оригинал)", "Saved to Photos (original)") : (err?.localizedDescription ?? L10n.t("Не удалось сохранить формат", "Failed to save format")))
                }
            }
        }
    }

    private func moveStagingToDownloads(from tempURL: URL, preferredName: String, sourceURL: String, size: Int64) -> String {
        let unique = DownloadsManager.shared.uniqueFilename(preferred: preferredName)
        let dest = DownloadsManager.shared.downloadsDirectory.appendingPathComponent(unique)
        try? FileManager.default.removeItem(at: dest)
        try? FileManager.default.moveItem(at: tempURL, to: dest)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: dest.path)
        DownloadsManager.shared.registerCompleted(filename: unique, sourceURL: sourceURL, fileSize: size)
        return unique
    }

    // MARK: - Native Streaming File Download (Full Throughput, Zero Byte-Loop Overhead)

    private func downloadDirectNative(
        videoID: String,
        downloadID: UUID?,
        url: URL,
        destination: URL,
        finalFilename: String,
        useTorProxy: Bool,
        referer: String?,
        cookieHeader: String?,
        userAgent: String?
    ) async throws -> Int64 {
        var req = URLRequest(url: url)
        req.timeoutInterval = 90
        if let referer, !referer.isEmpty { req.setValue(referer, forHTTPHeaderField: "Referer") }
        if let cookieHeader, !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        if let userAgent, !userAgent.isEmpty { req.setValue(userAgent, forHTTPHeaderField: "User-Agent") }

        let cfg = makeSessionConfiguration(useTorProxy: useTorProxy)
        let delegate = StreamingDownloadDelegate(destination: destination) { [weak self] received, expected in
            Task { @MainActor in
                guard let self else { return }
                let pct = expected > 0 ? min(0.99, Double(received) / Double(expected)) : 0.45
                let mb = Double(received) / 1_048_576.0
                self.progressByID[videoID] = pct
                self.statusByID[videoID] = expected > 0
                    ? String(format: "%.1f / %.1f МБ", mb, Double(expected) / 1_048_576.0)
                    : String(format: "%.1f МБ", mb)
                if let downloadID {
                    DownloadsManager.shared.updateProgress(id: downloadID, progress: pct, size: received)
                }
            }
        }
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let totalBytes = try await withTaskCancellationHandler {
            try await delegate.start(request: req, on: session)
        } onCancel: {
            delegate.cancelTask()
        }
        if let downloadID {
            DownloadsManager.shared.markDone(id: downloadID, finalFilename: finalFilename, size: totalBytes)
        }
        return totalBytes
    }

    // MARK: - Unencrypted HLS (.m3u8) Downloader (Detects fMP4 vs MPEG-TS Honestly)

    private func downloadHLS(
        videoID: String,
        downloadID: UUID?,
        playlistURL: URL,
        stagingURL: URL,
        baseTitle: String,
        saveToFiles: Bool,
        session: URLSession,
        referer: String?,
        cookieHeader: String?,
        userAgent: String?
    ) async throws -> (fileURL: URL, filename: String, size: Int64) {
        func fetchData(_ url: URL, retries: Int = 1) async throws -> Data {
            var lastError: Error?
            for attempt in 0...retries {
                do {
                    var req = URLRequest(url: url)
                    req.timeoutInterval = 30
                    if let referer, !referer.isEmpty { req.setValue(referer, forHTTPHeaderField: "Referer") }
                    if let cookieHeader, !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
                    if let userAgent, !userAgent.isEmpty { req.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
                    let (data, resp) = try await session.data(for: req)
                    guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                        throw NSError(domain: "DarkOnionVideo", code: 2, userInfo: [NSLocalizedDescriptionKey: L10n.t("Плейлист недоступен", "Playlist unavailable")])
                    }
                    return data
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    lastError = error
                    if attempt < retries {
                        try? await Task.sleep(nanoseconds: 350_000_000)
                    }
                }
            }
            throw lastError ?? NSError(domain: "DarkOnionVideo", code: 2, userInfo: [NSLocalizedDescriptionKey: L10n.t("Ошибка сегмента", "Segment failed")])
        }

        let rootText = String(data: try await fetchData(playlistURL), encoding: .utf8) ?? ""
        if rootText.contains("#EXT-X-KEY") && !rootText.contains("METHOD=NONE") {
            throw NSError(domain: "DarkOnionVideo", code: 3, userInfo: [NSLocalizedDescriptionKey: L10n.t("Поток защищён DRM / шифрованием", "Stream is DRM/key protected")])
        }

        var mediaURL = playlistURL
        var mediaText = rootText

        if rootText.contains("#EXT-X-STREAM-INF") {
            let lines = rootText.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            var bestPixels = -1
            var bestBW = -1
            var bestVariant: URL?
            for idx in 0..<lines.count where lines[idx].hasPrefix("#EXT-X-STREAM-INF") {
                var bw = 0
                if let range = lines[idx].range(of: "BANDWIDTH=") {
                    bw = Int(lines[idx][range.upperBound...].prefix { $0.isNumber }) ?? 0
                }
                var pixels = 0
                if let rRange = lines[idx].range(of: "RESOLUTION=") {
                    let token = lines[idx][rRange.upperBound...].prefix { $0.isNumber || $0 == "x" || $0 == "X" }
                    let dims = token.lowercased().split(separator: "x")
                    if dims.count == 2, let w = Int(dims[0]), let h = Int(dims[1]) {
                        pixels = w * h
                    }
                }
                if idx + 1 < lines.count, !lines[idx + 1].isEmpty, !lines[idx + 1].hasPrefix("#"),
                   let variant = URL(string: lines[idx + 1], relativeTo: playlistURL)?.absoluteURL,
                   (pixels > bestPixels || (pixels == bestPixels && bw >= bestBW)) {
                    bestPixels = pixels
                    bestBW = bw
                    bestVariant = variant
                }
            }
            if let bestVariant {
                mediaURL = bestVariant
                mediaText = String(data: try await fetchData(bestVariant), encoding: .utf8) ?? ""
                if mediaText.contains("#EXT-X-KEY") && !mediaText.contains("METHOD=NONE") {
                    throw NSError(domain: "DarkOnionVideo", code: 3, userInfo: [NSLocalizedDescriptionKey: L10n.t("Поток защищён DRM / шифрованием", "Stream is DRM/key protected")])
                }
            }
        }

        var initMapURL: URL?
        let mediaLines = mediaText.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        for line in mediaLines where line.hasPrefix("#EXT-X-MAP:") {
            if let uRange = line.range(of: "URI=\"") {
                let tail = line[uRange.upperBound...]
                if let end = tail.firstIndex(of: "\"") {
                    let rel = String(tail[..<end])
                    initMapURL = URL(string: rel, relativeTo: mediaURL)?.absoluteURL
                }
            }
        }

        let segments: [URL] = mediaLines
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .compactMap { URL(string: $0, relativeTo: mediaURL)?.absoluteURL }

        guard !segments.isEmpty else {
            throw NSError(domain: "DarkOnionVideo", code: 4, userInfo: [NSLocalizedDescriptionKey: L10n.t("Сегменты видео не найдены", "No video segments found")])
        }

        FileManager.default.createFile(atPath: stagingURL.path, contents: nil, attributes: [.protectionKey: FileProtectionType.complete])
        let handle = try FileHandle(forWritingTo: stagingURL)
        defer { try? handle.close() }

        var totalBytes: Int64 = 0
        var detectedTS = false

        if let initMapURL {
            let mapData = try await fetchData(initMapURL)
            try handle.write(contentsOf: mapData)
            totalBytes += Int64(mapData.count)
        }

        var lastUIUpdate = Date.distantPast
        for (idx, segURL) in segments.enumerated() {
            try Task.checkCancellation()
            let segData = try await fetchData(segURL)
            if idx == 0 && initMapURL == nil, let first = segData.first, first == 0x47 {
                detectedTS = true
            }
            try handle.write(contentsOf: segData)
            totalBytes += Int64(segData.count)
            let now = Date()
            if idx == segments.count - 1 || now.timeIntervalSince(lastUIUpdate) > 0.16 {
                lastUIUpdate = now
                let pct = Double(idx + 1) / Double(segments.count)
                progressByID[videoID] = pct
                statusByID[videoID] = "\(idx + 1)/\(segments.count) • \(String(format: "%.1f МБ", Double(totalBytes) / 1_048_576.0))"
                if let downloadID {
                    DownloadsManager.shared.updateProgress(id: downloadID, progress: pct, size: totalBytes)
                }
            }
        }

        var finalURL = stagingURL
        var finalName = stagingURL.lastPathComponent
        if detectedTS {
            let tsName = saveToFiles ? DownloadsManager.shared.uniqueFilename(preferred: "\(baseTitle).ts") : "\(baseTitle).ts"
            let tsURL = stagingURL.deletingPathExtension().appendingPathExtension("ts")
            let target = saveToFiles ? DownloadsManager.shared.downloadsDirectory.appendingPathComponent(tsName) : tsURL
            try? FileManager.default.removeItem(at: target)
            try? FileManager.default.moveItem(at: stagingURL, to: target)
            finalURL = target
            finalName = tsName
        }

        if let downloadID {
            DownloadsManager.shared.markDone(id: downloadID, finalFilename: finalName, size: totalBytes)
        }
        return (finalURL, finalName, totalBytes)
    }

    // MARK: - Helpers

    private func makeSessionConfiguration(useTorProxy: Bool) -> URLSessionConfiguration {
        let cfg = URLSessionConfiguration.ephemeral
        if useTorProxy {
            let port = Int(TorManager.shared.socksPort > 0 ? TorManager.shared.socksPort : 9150)
            cfg.connectionProxyDictionary = [
                kCFNetworkProxiesHTTPEnable as String: 0,
                kCFNetworkProxiesSOCKSEnable as String: 1,
                kCFNetworkProxiesSOCKSProxy as String: "127.0.0.1",
                kCFNetworkProxiesSOCKSPort as String: port
            ]
        }
        return cfg
    }

    private func makeSession(useTorProxy: Bool) -> URLSession {
        URLSession(configuration: makeSessionConfiguration(useTorProxy: useTorProxy))
    }

    private func sanitizeFilename(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "\\/:*?\"<>|\n\r\t")
        let stripped = raw.components(separatedBy: forbidden).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(stripped.prefix(48))
    }
}

// MARK: - Native URLSessionDownloadTask Delegate (Zero Byte-by-Byte Loop)

private final class StreamingDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let onProgress: @Sendable (Int64, Int64) -> Void
    private var continuation: CheckedContinuation<Int64, Error>?
    private var downloadTask: URLSessionDownloadTask?
    private var lastUpdate = Date.distantPast
    private var finalSize: Int64 = 0
    private let lock = NSLock()

    init(destination: URL, onProgress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.destination = destination
        self.onProgress = onProgress
    }

    func start(request: URLRequest, on session: URLSession) async throws -> Int64 {
        try await withCheckedThrowingContinuation { cont in
            lock.lock()
            self.continuation = cont
            let task = session.downloadTask(with: request)
            self.downloadTask = task
            lock.unlock()
            task.resume()
        }
    }

    func cancelTask() {
        lock.lock()
        let task = downloadTask
        lock.unlock()
        task?.cancel()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let now = Date()
        lock.lock()
        let shouldEmit = now.timeIntervalSince(lastUpdate) > 0.16 || (totalBytesExpectedToWrite > 0 && totalBytesWritten >= totalBytesExpectedToWrite)
        if shouldEmit { lastUpdate = now }
        lock.unlock()
        if shouldEmit {
            onProgress(totalBytesWritten, totalBytesExpectedToWrite)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            finish(with: .failure(NSError(domain: "DarkOnionVideo", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])))
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            let attrs = try? FileManager.default.attributesOfItem(atPath: destination.path)
            let size = (attrs?[.size] as? Int64) ?? downloadTask.countOfBytesReceived
            lock.lock()
            finalSize = size
            lock.unlock()
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: destination.path)
        } catch {
            finish(with: .failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled {
                finish(with: .failure(CancellationError()))
            } else {
                finish(with: .failure(error))
            }
        } else {
            lock.lock()
            let size = finalSize > 0 ? finalSize : task.countOfBytesReceived
            lock.unlock()
            finish(with: .success(size))
        }
    }

    private func finish(with result: Result<Int64, Error>) {
        lock.lock()
        guard let cont = continuation else {
            lock.unlock()
            return
        }
        continuation = nil
        downloadTask = nil
        lock.unlock()
        cont.resume(with: result)
    }
}
