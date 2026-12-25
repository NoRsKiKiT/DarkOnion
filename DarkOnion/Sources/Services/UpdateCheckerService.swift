import Foundation
import Combine

struct GitHubUpdateInfo: Equatable {
    let releaseTitle: String
    let publishedAt: Date?
    let releaseCommitSHA: String
    let remoteCommitSHA: String
    let remoteCommitMessage: String
    let ipaDownloadURL: URL?
    let ipaSizeBytes: Int64
    let releasePageURL: URL
    let releaseNotes: String
    let isNewerBuild: Bool

    var formattedSize: String {
        guard ipaSizeBytes > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: ipaSizeBytes, countStyle: .file)
    }

    var formattedDate: String {
        guard let publishedAt else { return "—" }
        let df = DateFormatter()
        df.locale = Locale(identifier: AppSettings.shared.language == .ru ? "ru_RU" : "en_US")
        df.dateStyle = .medium
        df.timeStyle = .short
        return df.string(from: publishedAt)
    }
}

@MainActor
final class UpdateCheckerService: ObservableObject {
    static let shared = UpdateCheckerService()

    enum CheckState: Equatable {
        case idle
        case checking
        case upToDate(GitHubUpdateInfo)
        case updateAvailable(GitHubUpdateInfo)
        case failed(String)
    }

    @Published var state: CheckState = .idle
    @Published var lastCheckedAt: Date?

    let ownerRepo = "NoRsKiKiT/DarkOnion"

    var installedCommitSHA: String {
        (Bundle.main.object(forInfoDictionaryKey: "DarkOnionBuildCommit") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "local"
    }

    var installedBuildDate: Date? {
        guard let str = Bundle.main.object(forInfoDictionaryKey: "DarkOnionBuildDate") as? String, !str.isEmpty else {
            return nil
        }
        return ISO8601DateFormatter().date(from: str)
    }

    var formattedInstalledBuildDate: String {
        guard let installedBuildDate else { return L10n.t("Локальная сборка", "Local build") }
        let df = DateFormatter()
        df.locale = Locale(identifier: AppSettings.shared.language == .ru ? "ru_RU" : "en_US")
        df.dateStyle = .medium
        df.timeStyle = .short
        return df.string(from: installedBuildDate)
    }

    var hasUpdateBadge: Bool {
        if case .updateAvailable = state { return true }
        return false
    }

    private init() {}

    func checkForUpdates(useTorProxy: Bool = false) async {
        guard state != .checking else { return }
        if useTorProxy && !TorManager.shared.phase.isConnected {
            state = .failed(L10n.t("Сначала подключите Tor или отключите проверку через Tor.", "Connect Tor first or turn off checking via Tor."))
            return
        }
        state = .checking

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        if useTorProxy {
            let port = Int(TorManager.shared.socksPort > 0 ? TorManager.shared.socksPort : 9150)
            cfg.connectionProxyDictionary = [
                kCFNetworkProxiesHTTPEnable as String: 0,
                kCFNetworkProxiesSOCKSEnable as String: 1,
                kCFNetworkProxiesSOCKSProxy as String: "127.0.0.1",
                kCFNetworkProxiesSOCKSPort as String: port
            ]
        }
        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }

        do {
            guard let releaseURL = URL(string: "https://api.github.com/repos/\(ownerRepo)/releases/latest") else {
                state = .failed(L10n.t("Некорректный адрес репозитория.", "Invalid repository URL."))
                return
            }
            var relReq = URLRequest(url: releaseURL)
            relReq.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            relReq.setValue("DarkOnion-iOS/1.0", forHTTPHeaderField: "User-Agent")
            let (relData, relResp) = try await session.data(for: relReq)
            guard let http = relResp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                state = .failed(L10n.t("GitHub недоступен. Попробуйте с VPN или Tor.", "GitHub unreachable. Try with VPN or Tor."))
                return
            }

            let relObj = (try? JSONSerialization.jsonObject(with: relData) as? [String: Any]) ?? [:]
            let relTitle = (relObj["name"] as? String) ?? "DarkOnion V 1.0"
            let rawNotes = (relObj["body"] as? String) ?? ""
            let releaseCommit = Self.extractBuildCommit(from: rawNotes)
            let cleanNotes = rawNotes
                .replacingOccurrences(of: #"<!--\s*build-commit:[a-fA-F0-9]{7,40}\s*-->"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let relPage = URL(string: (relObj["html_url"] as? String) ?? "") ?? releaseURL
            let iso = ISO8601DateFormatter()
            let published = (relObj["published_at"] as? String).flatMap { iso.date(from: $0) }

            var ipaURL: URL?
            var ipaSize: Int64 = 0
            if let assets = relObj["assets"] as? [[String: Any]],
               let ipa = assets.first(where: { ($0["name"] as? String)?.lowercased().hasSuffix(".ipa") == true }) {
                if let u = ipa["browser_download_url"] as? String { ipaURL = URL(string: u) }
                if let s = ipa["size"] as? Int64 { ipaSize = s }
                else if let s = ipa["size"] as? Int { ipaSize = Int64(s) }
            }

            // Fetch latest commit on main for visibility alongside permanent V 1.0 tag
            var remoteSHA = ""
            var remoteMsg = ""
            if let commitURL = URL(string: "https://api.github.com/repos/\(ownerRepo)/commits/main") {
                var cReq = URLRequest(url: commitURL)
                cReq.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                cReq.setValue("DarkOnion-iOS/1.0", forHTTPHeaderField: "User-Agent")
                if let (cData, cResp) = try? await session.data(for: cReq),
                   let cHTTP = cResp as? HTTPURLResponse, (200...299).contains(cHTTP.statusCode),
                   let cObj = try? JSONSerialization.jsonObject(with: cData) as? [String: Any] {
                    if let full = cObj["sha"] as? String { remoteSHA = String(full.prefix(7)) }
                    if let commitDict = cObj["commit"] as? [String: Any],
                       let msg = commitDict["message"] as? String {
                        remoteMsg = msg.components(separatedBy: .newlines).first ?? msg
                    }
                }
            }

            // Compare installed build SHA against the release's stamped SHA first;
            // fall back to published date with a 15-min CI buffer so a freshly installed IPA isn't flagged newer.
            let isNewer: Bool
            if installedCommitSHA != "local", !releaseCommit.isEmpty {
                isNewer = releaseCommit.lowercased() != installedCommitSHA.lowercased()
            } else if let instDate = installedBuildDate, let pub = published {
                isNewer = pub.timeIntervalSince(instDate) > 900
            } else if installedCommitSHA != "local", !remoteSHA.isEmpty {
                isNewer = remoteSHA.lowercased() != installedCommitSHA.lowercased()
            } else {
                isNewer = false
            }

            let info = GitHubUpdateInfo(
                releaseTitle: relTitle,
                publishedAt: published,
                releaseCommitSHA: releaseCommit.isEmpty ? "—" : releaseCommit,
                remoteCommitSHA: remoteSHA.isEmpty ? "—" : remoteSHA,
                remoteCommitMessage: remoteMsg,
                ipaDownloadURL: ipaURL,
                ipaSizeBytes: ipaSize,
                releasePageURL: relPage,
                releaseNotes: cleanNotes,
                isNewerBuild: isNewer
            )
            lastCheckedAt = Date()
            state = isNewer ? .updateAvailable(info) : .upToDate(info)
            if isNewer { Haptics.success() }
        } catch {
            state = .failed(L10n.t("Ошибка проверки: \(error.localizedDescription)", "Check failed: \(error.localizedDescription)"))
        }
    }

    private static func extractBuildCommit(from notes: String) -> String {
        let pattern = #"<!--\s*build-commit:([a-fA-F0-9]{7,40})\s*-->"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: notes, range: NSRange(notes.startIndex..., in: notes)),
              let range = Range(match.range(at: 1), in: notes) else {
            return ""
        }
        return String(notes[range].prefix(7))
    }
}
