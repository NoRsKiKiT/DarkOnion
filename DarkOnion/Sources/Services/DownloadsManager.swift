import Foundation
import Combine
import UIKit

@MainActor
final class DownloadsManager: ObservableObject {
    static let shared = DownloadsManager()

    @Published var items: [DownloadItem] = []

    private let storageKey = "DarkOnion.Downloads.v1"

    var downloadsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private init() {
        load()
    }

    func fileURL(for item: DownloadItem) -> URL {
        downloadsDirectory.appendingPathComponent(item.filename)
    }

    func registerCompleted(filename: String, sourceURL: String, fileSize: Int64) {
        let item = DownloadItem(filename: filename, sourceURL: sourceURL, fileSize: fileSize, progress: 1.0, isCompleted: true)
        items.insert(item, at: 0)
        save()
        Haptics.success()
    }

    func registerInProgress(filename: String, sourceURL: String) -> UUID {
        let item = DownloadItem(filename: filename, sourceURL: sourceURL, fileSize: 0, progress: 0.05, isCompleted: false)
        items.insert(item, at: 0)
        save()
        return item.id
    }

    func updateProgress(id: UUID, progress: Double, size: Int64? = nil) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].progress = progress
        if let size { items[idx].fileSize = size }
    }

    func markDone(id: UUID, finalFilename: String? = nil, size: Int64) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        if let finalFilename { items[idx].filename = finalFilename }
        items[idx].fileSize = size
        items[idx].progress = 1.0
        items[idx].isCompleted = true
        save()
        Haptics.success()
    }

    func markFailed(id: UUID, message: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].errorMessage = message
        items[idx].isCompleted = false
        save()
        Haptics.error()
    }

    func delete(_ item: DownloadItem) {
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

    func saveImageData(_ data: Data, suggestedName: String = "darkonion-image.jpg", sourceURL: String) -> Bool {
        let safe = uniqueFilename(preferred: suggestedName)
        let url = downloadsDirectory.appendingPathComponent(safe)
        do {
            try data.write(to: url)
            registerCompleted(filename: safe, sourceURL: sourceURL, fileSize: Int64(data.count))
            return true
        } catch {
            return false
        }
    }

    func uniqueFilename(preferred: String) -> String {
        let cleaned = preferred
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = cleaned.isEmpty ? "file-\(Int(Date().timeIntervalSince1970))" : cleaned
        let ns = base as NSString
        let stem = ns.deletingPathExtension
        let ext = ns.pathExtension
        var candidate = base
        var counter = 1
        while FileManager.default.fileExists(atPath: downloadsDirectory.appendingPathComponent(candidate).path) {
            candidate = ext.isEmpty ? "\(stem)-\(counter)" : "\(stem)-\(counter).\(ext)"
            counter += 1
        }
        return candidate
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([DownloadItem].self, from: data) else { return }
        items = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
