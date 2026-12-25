import SwiftUI
import Foundation

// MARK: - Search Engines

enum SearchEngine: String, CaseIterable, Codable, Identifiable {
    case duckDuckGoOnion = "ddg_onion"
    case torch = "torch"
    case ahmia = "ahmia"
    case haystak = "haystak"
    case brave = "brave"
    case wikipedia = "wikipedia"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .duckDuckGoOnion: return "DuckDuckGo"
        case .torch: return "Torch"
        case .ahmia: return "Ahmia"
        case .haystak: return "Haystak"
        case .brave: return "Brave"
        case .wikipedia: return "Wikipedia"
        }
    }

    var subtitle: String {
        switch self {
        case .duckDuckGoOnion: return ".onion • По умолчанию"
        case .torch: return ".onion • Старейший поиск"
        case .ahmia: return ".onion • Индекс скрытых сайтов"
        case .haystak: return ".onion • Крупная база"
        case .brave: return "Клирнет • Приватный"
        case .wikipedia: return "Энциклопедия"
        }
    }

    var homeURL: URL {
        switch self {
        case .duckDuckGoOnion:
            return URL(string: "https://duckduckgogg42xjoc72x3sjasowoarfbgcmvfimaftt6twagswzczad.onion/")!
        case .torch:
            return URL(string: "http://xmh57jrknzkhv6y3ls3ubitzfqnkrwxhopf5aygthi7d6rplyvk3noyd.onion/")!
        case .ahmia:
            return URL(string: "http://juhanurmihxlp77nkq76byazcldy2hlmovfu2epvl5ankdibsot4csyd.onion/")!
        case .haystak:
            return URL(string: "http://haystak5njsmn2hqkewecpaxetahtwhsbsa64jom2k22z5afxhnpxfid.onion/")!
        case .brave:
            return URL(string: "https://search.brave.com/")!
        case .wikipedia:
            return URL(string: "https://ru.wikipedia.org/")!
        }
    }

    func searchURL(for query: String) -> URL {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        switch self {
        case .duckDuckGoOnion:
            return URL(string: "https://duckduckgogg42xjoc72x3sjasowoarfbgcmvfimaftt6twagswzczad.onion/?q=\(encoded)")!
        case .torch:
            return URL(string: "http://xmh57jrknzkhv6y3ls3ubitzfqnkrwxhopf5aygthi7d6rplyvk3noyd.onion/cgi-bin/omega/omega?P=\(encoded)")!
        case .ahmia:
            return URL(string: "http://juhanurmihxlp77nkq76byazcldy2hlmovfu2epvl5ankdibsot4csyd.onion/search/?q=\(encoded)")!
        case .haystak:
            return URL(string: "http://haystak5njsmn2hqkewecpaxetahtwhsbsa64jom2k22z5afxhnpxfid.onion/?q=\(encoded)")!
        case .brave:
            return URL(string: "https://search.brave.com/search?q=\(encoded)")!
        case .wikipedia:
            return URL(string: "https://ru.wikipedia.org/w/index.php?search=\(encoded)")!
        }
    }

    var isOnion: Bool {
        homeURL.host?.hasSuffix(".onion") == true
    }
}

// MARK: - Tor & Network Models

enum TorMode: String, CaseIterable, Codable, Identifiable {
    case auto = "auto"
    case vpnDirect = "vpn_direct"
    case bridges = "bridges"
    case customSocks5 = "custom_socks5"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Авто (Умный)"
        case .vpnDirect: return "Поверх VPN"
        case .bridges: return "Мосты (РФ)"
        case .customSocks5: return "Свой SOCKS5"
        }
    }

    var shortLabel: String {
        switch self {
        case .auto: return "Авто"
        case .vpnDirect: return "VPN + Tor"
        case .bridges: return "Мосты"
        case .customSocks5: return "SOCKS5"
        }
    }

    var description: String {
        switch self {
        case .auto:
            return "Определяет VPN и выбирает самый быстрый путь: прямой Tor или лучшие мосты."
        case .vpnDirect:
            return "Для режима «сначала VPN, потом DarkOnion»: максимум скорости без лишнего слоя мостов."
        case .bridges:
            return "Подключается через obfs4 / WebTunnel / Snowflake для обхода блокировок в РФ."
        case .customSocks5:
            return "Маршрутизирует вкладки через ваш локальный SOCKS5-прокси (Orbot, Sing-box, Clash)."
        }
    }

    var systemImage: String {
        switch self {
        case .auto: return "sparkles"
        case .vpnDirect: return "shield.lefthalf.filled"
        case .bridges: return "point.3.connected.trianglepath.dotted"
        case .customSocks5: return "network"
        }
    }
}

enum BridgeTransport: String, CaseIterable, Codable, Identifiable {
    case all = "all"
    case obfs4 = "obfs4"
    case webtunnel = "webtunnel"
    case snowflake = "snowflake"
    case vanilla = "vanilla"
    case custom = "custom"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "Все"
        case .obfs4: return "obfs4"
        case .webtunnel: return "WebTunnel"
        case .snowflake: return "Snowflake"
        case .vanilla: return "Прямые"
        case .custom: return "Мои"
        }
    }
}

struct TorBridge: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var rawLine: String
    var transport: BridgeTransport
    var displayAddress: String
    var testHost: String
    var testPort: UInt16
    var isCustom: Bool = false
    var isEnabled: Bool = true
    var isSelected: Bool = false
    var latencyMs: Int?
    var lastStatus: BridgeStatus = .untested
    var lastTestedAt: Date?

    enum BridgeStatus: String, Codable {
        case untested
        case testing
        case online
        case offline
    }

    var shortFingerprint: String {
        let tokens = rawLine.split(separator: " ")
        for token in tokens where token.count == 40 && token.allSatisfy({ $0.isHexDigit }) {
            return String(token.prefix(8)).uppercased()
        }
        return displayAddress
    }

    var torrcLine: String {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("bridge ") {
            return trimmed
        }
        return "Bridge \(trimmed)"
    }
}

struct TorCircuitHop: Identifiable, Hashable {
    let id: String
    let role: String
    let nickname: String
    let ip: String
    let countryCode: String
    let countryName: String

    var flagEmoji: String {
        let code = countryCode.uppercased()
        guard code.count == 2 else { return "🌐" }
        let base: UInt32 = 127397
        var scalars = String.UnicodeScalarView()
        for scalar in code.unicodeScalars {
            guard let regional = UnicodeScalar(base + scalar.value) else { return "🌐" }
            scalars.append(regional)
        }
        return String(scalars)
    }
}

enum TorConnectionPhase: Equatable {
    case disconnected
    case connecting(progress: Int, summary: String)
    case connected
    case error(String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    var isConnecting: Bool {
        if case .connecting = self { return true }
        return false
    }

    var statusText: String {
        switch self {
        case .disconnected: return "Отключён"
        case .connecting(let p, _): return "Подключение \(p)%"
        case .connected: return "Подключён"
        case .error: return "Ошибка сети"
        }
    }
}

// MARK: - Browser & Vault Models

enum TabScope: String, CaseIterable, Codable, Identifiable {
    case regular = "regular"
    case incognito = "incognito"
    case vault = "vault"

    var id: String { rawValue }
}

enum VaultMediaType: String, CaseIterable, Codable, Identifiable {
    case auto = "auto"
    case comic = "comic"
    case video = "video"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Авто"
        case .comic: return "Комикс"
        case .video: return "Видео"
        }
    }

    var systemImage: String {
        switch self {
        case .auto: return "sparkles"
        case .comic: return "book.pages.fill"
        case .video: return "play.rectangle.fill"
        }
    }
}

enum VaultFilter: String, CaseIterable, Identifiable {
    case all = "all"
    case comics = "comics"
    case videos = "videos"
    case favorites = "favorites"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "Все"
        case .comics: return "Комиксы"
        case .videos: return "Видео"
        case .favorites: return "Избранное"
        }
    }
}

enum VaultSortOrder: String, CaseIterable, Codable, Identifiable {
    case recent = "recent"
    case title = "title"
    case domain = "domain"
    case pinnedFirst = "pinned"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recent: return "Недавние"
        case .title: return "По названию"
        case .domain: return "По сайту"
        case .pinnedFirst: return "Закреплённые"
        }
    }
}

struct VaultCollection: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var icon: String = "folder.fill"
    var colorHex: String = "6B7280"
}

struct TabItem: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var scope: TabScope
    var title: String
    var urlString: String?
    var createdAt: Date = Date()
    var lastAccessedAt: Date = Date()
    var isPinned: Bool = false
    var isFavoriteInVault: Bool = false
    var desktopMode: Bool = false
    var mediaType: VaultMediaType = .auto
    var collectionID: UUID?
    var scrollProgress: Double = 0
    var note: String = ""

    var url: URL? {
        guard let urlString, !urlString.isEmpty else { return nil }
        return URL(string: urlString)
    }

    var hostDisplay: String {
        guard let host = url?.host, !host.isEmpty else { return "Начальная страница" }
        return host.replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
    }

    var isOnion: Bool {
        url?.host?.hasSuffix(".onion") == true
    }

    var resolvedMediaType: VaultMediaType {
        if mediaType != .auto { return mediaType }
        let hay = "\(urlString ?? "") \(title)".lowercased()
        let comicKeys = ["comic", "manga", "doujin", "hentai", "rule34", "nhentai", "e-hentai", "chapter", "page", "reader", "комикс", "манга", "глава", "gallery", "mult", "art"]
        let videoKeys = ["video", "watch", "tube", "hub", "stream", "mp4", "m3u8", "xhamster", "xnxx", "xvideos", "pornhub", "spank", "видео", "смотреть", "ролик", "clip", "reel"]
        if videoKeys.contains(where: { hay.contains($0) }) { return .video }
        if comicKeys.contains(where: { hay.contains($0) }) { return .comic }
        return .comic
    }
}

struct FavoriteItem: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    var urlString: String
    var engineKey: String?
    var iconSymbol: String = "globe"
    var accentHex: String = "3B82F6"
    var isSystemPinned: Bool = false

    var url: URL? { URL(string: urlString) }
}

struct HistoryEntry: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    var urlString: String
    var visitedAt: Date = Date()
}

struct DownloadItem: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var filename: String
    var sourceURL: String
    var fileSize: Int64
    var createdAt: Date = Date()
    var progress: Double = 1.0
    var isCompleted: Bool = true
    var errorMessage: String?

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
}

// MARK: - Personalization Enums

enum WallpaperOption: String, CaseIterable, Codable, Identifiable {
    case titanium = "WallpaperTitanium"
    case obsidian = "WallpaperObsidian"
    case carbon = "WallpaperCarbon"
    case abyss = "WallpaperAbyss"
    case pureBlack = "pure_black"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .titanium: return "Titanium"
        case .obsidian: return "Obsidian Silk"
        case .carbon: return "Carbon Facets"
        case .abyss: return "Abyss Glass"
        case .pureBlack: return "Чистый OLED"
        }
    }

    var subtitle: String {
        switch self {
        case .titanium: return "Тёмный титан и стекло"
        case .obsidian: return "Матовый шёлк на чёрном"
        case .carbon: return "Геометрия анодирования"
        case .abyss: return "Сапфировая грань"
        case .pureBlack: return "0% свечения (#000000)"
        }
    }
}

enum AppAccentPalette: String, CaseIterable, Codable, Identifiable {
    case titanium = "titanium"
    case emerald = "emerald"
    case amethyst = "amethyst"
    case iceBlue = "ice_blue"
    case amber = "amber"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .titanium: return "Титан"
        case .emerald: return "Изумруд"
        case .amethyst: return "Аметист"
        case .iceBlue: return "Ледяной"
        case .amber: return "Янтарь"
        }
    }

    var color: Color {
        switch self {
        case .titanium: return Color(hex: "D1D5DB")
        case .emerald: return Color(hex: "34D399")
        case .amethyst: return Color(hex: "A78BFA")
        case .iceBlue: return Color(hex: "60A5FA")
        case .amber: return Color(hex: "FBBF24")
        }
    }
}

enum AlternateIconChoice: String, CaseIterable, Codable, Identifiable {
    case obsidian = "obsidian"
    case titanium = "AppIconTitanium"
    case emerald = "AppIconEmerald"
    case amethyst = "AppIconAmethyst"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .obsidian: return "Obsidian"
        case .titanium: return "Titanium"
        case .emerald: return "Emerald"
        case .amethyst: return "Amethyst"
        }
    }

    var previewAsset: String {
        switch self {
        case .obsidian: return "IconPreviewObsidian"
        case .titanium: return "IconPreviewTitanium"
        case .emerald: return "IconPreviewEmerald"
        case .amethyst: return "IconPreviewAmethyst"
        }
    }

    var systemAlternateName: String? {
        self == .obsidian ? nil : rawValue
    }
}

enum SecurityLevel: String, CaseIterable, Codable, Identifiable {
    case standard = "standard"
    case strict = "strict"
    case paranoid = "paranoid"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Стандартный"
        case .strict: return "Строгий"
        case .paranoid: return "Без JS"
        }
    }

    var description: String {
        switch self {
        case .standard: return "Полная совместимость, блокировка трекеров и рекламы."
        case .strict: return "Запрет всплывающих окон, усиленная защита от отпечатка и сторонних cookies."
        case .paranoid: return "Отключает JavaScript — идеально для максимальной анонимности в .onion."
        }
    }
}

enum AutoLockTimeout: Int, CaseIterable, Codable, Identifiable {
    case immediate = 0
    case oneMinute = 60
    case fiveMinutes = 300

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .immediate: return "Сразу"
        case .oneMinute: return "Через 1 мин"
        case .fiveMinutes: return "Через 5 мин"
        }
    }
}

enum VaultViewStyle: String, CaseIterable, Codable, Identifiable {
    case grid = "grid"
    case list = "list"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grid: return "Плитка"
        case .list: return "Список"
        }
    }
}

enum ToastStyle {
    case info
    case success
    case warning
    case error
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let systemImage: String
    var style: ToastStyle = .info
}
