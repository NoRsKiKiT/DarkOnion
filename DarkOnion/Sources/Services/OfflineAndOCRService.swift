import Foundation
import UIKit
import Vision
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

    var directory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("OfflineArchive", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private init() {
        load()
    }

    func fileURL(for item: OfflineArchiveItem) -> URL {
        directory.appendingPathComponent(item.filename)
    }

    func saveWebArchive(data: Data, title: String, sourceURL: String) {
        let safe = "page-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6)).webarchive"
        let url = directory.appendingPathComponent(safe)
        do {
            try data.write(to: url, options: .atomic)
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
            try data.write(to: url, options: .atomic)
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
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([OfflineArchiveItem].self, from: data) else { return }
        items = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// MARK: - On-Device Photo Text OCR (Vision) for Comic & Page Image Translation

enum ImageOCRService {
    static func recognizeText(from image: UIImage) async -> String {
        guard let cgImage = image.cgImage else { return "" }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest { req, _ in
                    let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
                    let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                    continuation.resume(returning: lines.joined(separator: "\n"))
                }
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.recognitionLanguages = ["en-US", "ja-JP", "ru-RU", "zh-Hans", "ko-KR"]
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(returning: "")
                }
            }
        }
    }

    static func downloadImageData(from url: URL, usingTor: Bool) async -> Data? {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 12
        if usingTor, let proxy = await TorManager.shared.activeProxyConfiguration {
            cfg.proxyConfigurations = [proxy]
        }
        let session = URLSession(configuration: cfg)
        guard let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }
        return data
    }
}
