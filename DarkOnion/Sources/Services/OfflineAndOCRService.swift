import Foundation
import UIKit
import Vision
import Photos
import Combine

// MARK: - Offline Page & Image Archive (Comic chapters & single photos)

struct OfflineArchiveItem: Codable, Identifiable, Hashable {
    enum Kind: String, Codable {
        case webArchive
        case image
    }
    var id: UUID = UUID()
    var title: String
    var sourceURL: String
    var filename: String
    var kind: Kind
    var byteSize: Int64
    var createdAt: Date = Date()

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: byteSize, countStyle: .file)
    }
}

@MainActor
final class OfflineArchiveManager: ObservableObject {
    static let shared = OfflineArchiveManager()
    @Published var items: [OfflineArchiveItem] = []

    private let key = "DarkOnion.OfflineArchive.v1"
    let directory: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("OfflineArchive", isDirectory: true)
        FileProtectionHelper.hardenDirectory(dir)
        self.directory = dir
        load()
    }

    func fileURL(for item: OfflineArchiveItem) -> URL {
        directory.appendingPathComponent(item.filename)
    }

    func saveWebArchive(data: Data, title: String, sourceURL: String) {
        let safe = "page-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6)).webarchive"
        let url = directory.appendingPathComponent(safe)
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            let entry = OfflineArchiveItem(
                title: title.isEmpty ? sourceURL : title,
                sourceURL: sourceURL,
                filename: safe,
                kind: .webArchive,
                byteSize: Int64(data.count)
            )
            items.insert(entry, at: 0)
            save()
            Haptics.success()
        } catch {
            Haptics.error()
        }
    }

    func saveImage(data: Data, title: String, sourceURL: String, ext: String = "jpg") {
        let safe = "img-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6)).\(ext)"
        let url = directory.appendingPathComponent(safe)
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            let entry = OfflineArchiveItem(
                title: title.isEmpty ? "Фото" : title,
                sourceURL: sourceURL,
                filename: safe,
                kind: .image,
                byteSize: Int64(data.count)
            )
            items.insert(entry, at: 0)
            save()
            Haptics.success()
        } catch {
            Haptics.error()
        }
    }

    func delete(_ item: OfflineArchiveItem) {
        try? FileManager.default.removeItem(at: fileURL(for: item))
        items.removeAll { $0.id == item.id }
        save()
    }

    func clearAll() {
        for item in items {
            try? FileManager.default.removeItem(at: fileURL(for: item))
        }
        items.removeAll()
        save()
    }

    private func load() {
        if let decoded = SecureCryptoBox.loadEncrypted([OfflineArchiveItem].self, forKey: key) {
            items = decoded
        }
    }

    private func save() {
        SecureCryptoBox.saveEncrypted(items, forKey: key)
    }
}

// MARK: - Original-Quality Photo Saver (Photos Gallery, Zero Recompression)

enum ImageSaveService {
    static func downloadOriginalImageData(
        from url: URL,
        usingTor: Bool,
        referer: String? = nil,
        cookieHeader: String? = nil,
        userAgent: String? = nil
    ) async -> (Data, String)? {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 25
        if usingTor, let proxy = await TorManager.shared.activeProxyConfiguration {
            cfg.proxyConfigurations = [proxy]
        }
        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }
        var req = URLRequest(url: url)
        if let referer, !referer.isEmpty { req.setValue(referer, forHTTPHeaderField: "Referer") }
        if let cookieHeader, !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        if let userAgent, !userAgent.isEmpty { req.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              !data.isEmpty else {
            return nil
        }
        let mime = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let urlExt = url.pathExtension.lowercased()
        let ext: String
        if ["jpg", "jpeg", "png", "gif", "webp", "heic", "avif", "bmp", "tif", "tiff"].contains(urlExt) {
            ext = urlExt
        } else if mime.contains("png") { ext = "png" }
        else if mime.contains("gif") { ext = "gif" }
        else if mime.contains("webp") { ext = "webp" }
        else if mime.contains("heic") { ext = "heic" }
        else if mime.contains("avif") { ext = "avif" }
        else { ext = "jpg" }
        return (data, ext)
    }

    static func saveOriginalImageToPhotos(data: Data, filename: String, completion: @escaping @MainActor (Bool, String) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in
                    completion(false, L10n.t("Разрешите доступ к Фото в Настройках iOS", "Allow Photos access in iOS Settings"))
                }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCreationRequest.forAsset()
                let opts = PHAssetResourceCreationOptions()
                opts.originalFilename = filename
                req.addResource(with: .photo, data: data, options: opts)
            }) { ok, err in
                if ok {
                    Task { @MainActor in
                        completion(true, L10n.t("Сохранено в галерею (оригинал)", "Saved to Photos (original)"))
                    }
                } else if let img = UIImage(data: data) {
                    // Fallback only if Photos rejects raw container (e.g. legacy WebP/AVIF)
                    PHPhotoLibrary.shared().performChanges({
                        PHAssetChangeRequest.creationRequestForAsset(from: img)
                    }) { ok2, err2 in
                        Task { @MainActor in
                            completion(ok2, ok2
                                ? L10n.t("Сохранено в галерею", "Saved to Photos")
                                : (err2?.localizedDescription ?? err?.localizedDescription ?? L10n.t("Не удалось сохранить фото", "Failed to save photo")))
                        }
                    }
                } else {
                    Task { @MainActor in
                        completion(false, err?.localizedDescription ?? L10n.t("Не удалось сохранить фото", "Failed to save photo"))
                    }
                }
            }
        }
    }
}

// MARK: - On-Device Photo Text OCR (Vision) for Comic & Page Image Translation

struct OCRTextBlock: Identifiable, Equatable {
    let id: UUID = UUID()
    let text: String
    /// Normalized Vision coordinates (origin at bottom-left, 0...1)
    let boundingBox: CGRect
    var translatedText: String? = nil
    var bgHex: String = "#121216"
    var fgHex: String = "#FFFFFF"

    var displayText: String {
        if let t = translatedText, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return t
        }
        return text
    }
}

enum ImageOCRService {
    private static let cacheLock = NSLock()
    private static var resultCache: [String: [OCRTextBlock]] = [:]
    private static var cacheOrder: [String] = []
    private static let maxCachedImages = 80

    static func cachedBlocks(forKey key: String) -> [OCRTextBlock]? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return resultCache[key]
    }

    static func storeCachedBlocks(_ blocks: [OCRTextBlock], forKey key: String) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        resultCache[key] = blocks
        cacheOrder.removeAll { $0 == key }
        cacheOrder.append(key)
        while cacheOrder.count > maxCachedImages {
            let oldest = cacheOrder.removeFirst()
            resultCache.removeValue(forKey: oldest)
        }
    }

    static func recognizeBlocks(from image: UIImage) async -> [OCRTextBlock] {
        guard let cgImage = normalizedCGImage(image, maxDimension: 1680),
              cgImage.width > 12, cgImage.height > 12 else { return [] }
        return await withCheckedContinuation { continuation in
            let lock = NSLock()
            var didResume = false
            func finish(_ value: [OCRTextBlock]) {
                lock.lock()
                let should = !didResume
                didResume = true
                lock.unlock()
                if should { continuation.resume(returning: value) }
            }
            DispatchQueue.global(qos: .userInitiated).async {
                autoreleasepool {
                    let sampler = PixelColorSampler(cgImage: cgImage)
                    let request = VNRecognizeTextRequest { req, _ in
                        let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
                        let rawBlocks = observations.compactMap { obs -> OCRTextBlock? in
                            guard let best = obs.topCandidates(1).first,
                                  best.confidence >= 0.25 else { return nil }
                            let text = best.string.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard Self.isMeaningfulDialogue(text) else { return nil }
                            let colors = sampler?.sampleBubbleColors(boundingBox: obs.boundingBox) ?? ("#FFFFFF", "#111111")
                            return OCRTextBlock(text: text, boundingBox: obs.boundingBox, bgHex: colors.0, fgHex: colors.1)
                        }
                        finish(Self.mergeComicBubbles(rawBlocks))
                    }
                    request.recognitionLevel = .accurate
                    request.usesLanguageCorrection = true
                    request.minimumTextHeight = 0.012
                    request.recognitionLanguages = ["en-US", "ja-JP", "ru-RU", "zh-Hans", "ko-KR"]
                    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                    do {
                        try handler.perform([request])
                    } catch {
                        finish([])
                    }
                }
            }
        }
    }

    private static func isMeaningfulDialogue(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        return letters.count >= 2
    }

    private static func hexLuminance(_ hex: String) -> Double {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else { return 0.5 }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        return 0.299 * r + 0.587 * g + 0.114 * b
    }

    /// Merges stacked OCR lines belonging to the same comic speech bubble so translation
    /// receives full natural sentences instead of disconnected fragments.
    private static func mergeComicBubbles(_ input: [OCRTextBlock]) -> [OCRTextBlock] {
        guard input.count > 1 else { return input }
        // Sort top-to-bottom in Vision coords (higher maxY is higher on page), then left-to-right
        let sorted = input.sorted {
            if abs($0.boundingBox.maxY - $1.boundingBox.maxY) > 0.012 {
                return $0.boundingBox.maxY > $1.boundingBox.maxY
            }
            return $0.boundingBox.minX < $1.boundingBox.minX
        }
        var groups: [[OCRTextBlock]] = []
        for block in sorted {
            var placed = false
            let bb = block.boundingBox
            let lum = hexLuminance(block.bgHex)
            for idx in groups.indices {
                guard let last = groups[idx].last else { continue }
                let lb = last.boundingBox
                let avgH = max(0.012, (bb.height + lb.height) * 0.5)
                let verticalGap = lb.minY - bb.maxY
                let xOverlap = min(bb.maxX, lb.maxX) - max(bb.minX, lb.minX)
                let minW = max(0.01, min(bb.width, lb.width))
                let centerDelta = abs(bb.midX - lb.midX)
                let maxCenterDelta = max(bb.width, lb.width) * 0.45
                let sameTone = abs(lum - hexLuminance(last.bgHex)) < 0.26

                if sameTone &&
                    verticalGap >= -avgH * 0.45 &&
                    verticalGap <= avgH * 1.18 &&
                    (xOverlap / minW >= 0.24 || centerDelta <= maxCenterDelta) {
                    groups[idx].append(block)
                    placed = true
                    break
                }
            }
            if !placed {
                groups.append([block])
            }
        }

        return groups.map { group in
            guard group.count > 1 else { return group[0] }
            let ordered = group.sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
            var mergedText = ""
            var unionBox = ordered[0].boundingBox
            for item in ordered {
                unionBox = unionBox.union(item.boundingBox)
                let piece = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if mergedText.isEmpty {
                    mergedText = piece
                } else if mergedText.hasSuffix("-") && piece.first?.isLetter == true {
                    mergedText.removeLast()
                    mergedText += piece
                } else {
                    mergedText += " " + piece
                }
            }
            return OCRTextBlock(
                text: mergedText,
                boundingBox: unionBox,
                bgHex: ordered[0].bgHex,
                fgHex: ordered[0].fgHex
            )
        }
    }

    private final class PixelColorSampler {
        let width: Int
        let height: Int
        private var bytes: [UInt8]

        init?(cgImage: CGImage) {
            let maxSide = 512
            let scale = min(1.0, Double(maxSide) / Double(max(cgImage.width, cgImage.height)))
            let w = max(16, Int(Double(cgImage.width) * scale))
            let h = max(16, Int(Double(cgImage.height) * scale))
            var data = [UInt8](repeating: 255, count: w * h * 4)
            let cs = CGColorSpaceCreateDeviceRGB()
            let drawn = data.withUnsafeMutableBytes { rawBuf -> Bool in
                guard let base = rawBuf.baseAddress,
                      let ctx = CGContext(
                          data: base,
                          width: w,
                          height: h,
                          bitsPerComponent: 8,
                          bytesPerRow: w * 4,
                          space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                      ) else { return false }
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard drawn else { return nil }
            self.width = w
            self.height = h
            self.bytes = data
        }

        func sampleBubbleColors(boundingBox b: CGRect) -> (String, String) {
            // Sample perimeter just outside text glyphs (Vision origin is bottom-left; CGContext bitmap origin is top-left)
            let minX = max(0, Int((b.minX - 0.008) * CGFloat(width)))
            let maxX = min(width - 1, Int((b.maxX + 0.008) * CGFloat(width)))
            let minY = max(0, Int((1.0 - (b.maxY + 0.008)) * CGFloat(height)))
            let maxY = min(height - 1, Int((1.0 - (b.minY - 0.008)) * CGFloat(height)))
            let midX = (minX + maxX) / 2
            let midY = (minY + maxY) / 2
            let q1X = (minX + midX) / 2
            let q3X = (midX + maxX) / 2
            let points: [(Int, Int)] = [
                (minX, minY), (q1X, minY), (midX, minY), (q3X, minY), (maxX, minY),
                (minX, maxY), (q1X, maxY), (midX, maxY), (q3X, maxY), (maxX, maxY),
                (minX, midY), (maxX, midY)
            ]
            var rs: [Int] = [], gs: [Int] = [], bs: [Int] = []
            for (x, y) in points {
                let offset = (y * width + x) * 4
                guard offset + 2 < bytes.count else { continue }
                rs.append(Int(bytes[offset]))
                gs.append(Int(bytes[offset + 1]))
                bs.append(Int(bytes[offset + 2]))
            }
            guard !rs.isEmpty else { return ("#FFFFFF", "#111111") }
            rs.sort(); gs.sort(); bs.sort()
            let r = rs[rs.count / 2]
            let g = gs[gs.count / 2]
            let bVal = bs[bs.count / 2]
            let luminance = 0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(bVal)
            let bgHex = String(format: "#%02X%02X%02X", r, g, bVal)
            let fgHex = luminance >= 145 ? "#111111" : "#FFFFFF"
            return (bgHex, fgHex)
        }
    }

    static func recognizeText(from image: UIImage) async -> String {
        let blocks = await recognizeBlocks(from: image)
        return blocks.map(\.text).joined(separator: "\n")
    }

    private static func normalizedCGImage(_ image: UIImage, maxDimension: CGFloat = 1800) -> CGImage? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image.cgImage }
        let longest = max(size.width, size.height)
        let ratio = longest > maxDimension ? (maxDimension / longest) : 1.0
        // If already upright and within bounds, reuse cgImage directly to save memory.
        if ratio == 1.0 && image.imageOrientation == .up, let cg = image.cgImage {
            return cg
        }
        let targetSize = CGSize(width: max(1, (size.width * ratio).rounded()), height: max(1, (size.height * ratio).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return rendered.cgImage ?? image.cgImage
    }

    static func downloadImageData(from url: URL, usingTor: Bool, referer: String? = nil, cookieHeader: String? = nil, userAgent: String? = nil) async -> Data? {
        await ImageSaveService.downloadOriginalImageData(from: url, usingTor: usingTor, referer: referer, cookieHeader: cookieHeader, userAgent: userAgent)?.0
    }
}
