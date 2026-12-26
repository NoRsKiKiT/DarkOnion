import SwiftUI
import Foundation

// MARK: - Search Engines

enum SearchEngine: String, CaseIterable, Codable, Identifiable {
    case torch = "torch"
    case ahmia = "ahmia"
    case haystak = "haystak"
    case youtube = "youtube"
    case apple = "apple"
    case wikipedia = "wikipedia"
    case duckDuckGoOnion = "ddg_onion"
    case brave = "brave"
    case google = "google"

    var id: String { rawValue }

    static let startPageDefaults: [SearchEngine] = [
        .torch, .ahmia, .haystak, .youtube, .apple, .wikipedia
    ]

    static let selectableSearchEngines: [SearchEngine] = [
        .duckDuckGoOnion, .brave, .google, .torch, .ahmia, .haystak, .wikipedia
    ]

    var title: String {
        switch self {
        case .torch: return "Torch"
        case .ahmia: return "Ahmia"
        case .haystak: return "Haystak"
        case .youtube: return "YouTube"
        case .apple: return "Apple"
        case .wikipedia: return "Wikipedia"
        case .duckDuckGoOnion: return "DuckDuckGo"
        case .brave: return "Brave"
        case .google: return "Google"
        }
    }

    var homeURL: URL {
        switch self {
        case .torch:
            return URL(string: "http://xmh57jrknzkhv6y3ls3ubitzfqnkrwxhopf5aygthi7d6rplyvk3noyd.onion/")!
        case .ahmia:
            return URL(string: "http://juhanurmihxlp77nkq76byazcldy2hlmovfu2epvl5ankdibsot4csyd.onion/")!
        case .haystak:
            return URL(string: "http://haystak5njsmn2hqkewecpaxetahtwhsbsa64jom2k22z5afxhnpxfid.onion/")!
        case .youtube:
            return URL(string: "https://www.youtube.com/")!
        case .apple:
            return URL(string: "https://www.apple.com/")!
        case .wikipedia:
            return URL(string: "https://ru.wikipedia.org/")!
        case .duckDuckGoOnion:
            return URL(string: "https://duckduckgogg42xjoc72x3sjasowoarfbgcmvfimaftt6twagswzczad.onion/")!
        case .brave:
            return URL(string: "https://search.brave.com/")!
        case .google:
            return URL(string: "https://www.google.com/")!
        }
    }

    func searchURL(for query: String) -> URL {
        guard var components = URLComponents(url: homeURL, resolvingAgainstBaseURL: false) else {
            return homeURL
        }
        switch self {
        case .torch:
            components.path = "/cgi-bin/omega/omega"
            components.queryItems = [URLQueryItem(name: "P", value: query)]
        case .ahmia:
            components.path = "/search/"
            components.queryItems = [URLQueryItem(name: "q", value: query)]
        case .haystak:
            components.queryItems = [URLQueryItem(name: "q", value: query)]
        case .youtube:
            components.path = "/results"
            components.queryItems = [URLQueryItem(name: "search_query", value: query)]
        case .apple:
            components.path = "/us/search/\(query)"
        case .wikipedia:
            components.path = "/w/index.php"
            components.queryItems = [URLQueryItem(name: "search", value: query)]
        case .duckDuckGoOnion:
            components.queryItems = [URLQueryItem(name: "q", value: query)]
        case .brave:
            components.path = "/search"
            components.queryItems = [URLQueryItem(name: "q", value: query)]
        case .google:
            components.path = "/search"
            components.queryItems = [URLQueryItem(name: "q", value: query)]
        }
        return components.url ?? homeURL
    }

    var isOnion: Bool { homeURL.host?.hasSuffix(".onion") == true }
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
        case .auto: return "Определяет VPN и выбирает быстрый путь: прямой Tor или лучшие мосты."
        case .vpnDirect: return "Для режима «VPN → DarkOnion»: максимум скорости без лишнего слоя мостов."
        case .bridges: return "obfs4 / WebTunnel / Snowflake для обхода блокировок в РФ с авто-переключением."
        case .customSocks5: return "Свой локальный SOCKS5-прокси (Orbot, Sing-box, Clash)."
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

struct TorCountryOption: Identifiable, Hashable {
    let code: String
    let name: String
    let flag: String
    var id: String { code }

    static let presets: [TorCountryOption] = [
        TorCountryOption(code: "", name: "Авто (быстрый)", flag: "🌐"),
        TorCountryOption(code: "nl", name: "Нидерланды", flag: "🇳🇱"),
        TorCountryOption(code: "de", name: "Германия", flag: "🇩🇪"),
        TorCountryOption(code: "ch", name: "Швейцария", flag: "🇨🇭"),
        TorCountryOption(code: "fi", name: "Финляндия", flag: "🇫🇮"),
        TorCountryOption(code: "se", name: "Швеция", flag: "🇸🇪"),
        TorCountryOption(code: "fr", name: "Франция", flag: "🇫🇷"),
        TorCountryOption(code: "gb", name: "Великобритания", flag: "🇬🇧"),
        TorCountryOption(code: "at", name: "Австрия", flag: "🇦🇹"),
        TorCountryOption(code: "ro", name: "Румыния", flag: "🇷🇴"),
        TorCountryOption(code: "us", name: "США", flag: "🇺🇸"),
        TorCountryOption(code: "jp", name: "Япония", flag: "🇯🇵")
    ]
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

enum NetworkKind: String, Codable {
    case wifi
    case cellular
    case other

    var title: String {
        switch self {
        case .wifi: return "Wi-Fi"
        case .cellular: return "LTE / 5G"
        case .other: return "Сеть"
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
    var workedOnWifi: Bool = false
    var workedOnCellular: Bool = false

    enum BridgeStatus: String, Codable {
        case untested
        case testing
        case online
        case offline
    }

    init(
        id: UUID = UUID(),
        rawLine: String,
        transport: BridgeTransport,
        displayAddress: String,
        testHost: String,
        testPort: UInt16,
        isCustom: Bool = false,
        isEnabled: Bool = true,
        isSelected: Bool = false,
        latencyMs: Int? = nil,
        lastStatus: BridgeStatus = .untested,
        lastTestedAt: Date? = nil,
        workedOnWifi: Bool = false,
        workedOnCellular: Bool = false
    ) {
        self.id = id; self.rawLine = rawLine; self.transport = transport
        self.displayAddress = displayAddress; self.testHost = testHost; self.testPort = testPort
        self.isCustom = isCustom; self.isEnabled = isEnabled; self.isSelected = isSelected
        self.latencyMs = latencyMs; self.lastStatus = lastStatus; self.lastTestedAt = lastTestedAt
        self.workedOnWifi = workedOnWifi; self.workedOnCellular = workedOnCellular
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        rawLine = try c.decode(String.self, forKey: .rawLine)
        transport = try c.decode(BridgeTransport.self, forKey: .transport)
        displayAddress = try c.decode(String.self, forKey: .displayAddress)
        testHost = try c.decode(String.self, forKey: .testHost)
        testPort = try c.decode(UInt16.self, forKey: .testPort)
        isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? false
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        isSelected = try c.decodeIfPresent(Bool.self, forKey: .isSelected) ?? false
        latencyMs = try c.decodeIfPresent(Int.self, forKey: .latencyMs)
        lastStatus = try c.decodeIfPresent(BridgeStatus.self, forKey: .lastStatus) ?? .untested
        lastTestedAt = try c.decodeIfPresent(Date.self, forKey: .lastTestedAt)
        workedOnWifi = try c.decodeIfPresent(Bool.self, forKey: .workedOnWifi) ?? false
        workedOnCellular = try c.decodeIfPresent(Bool.self, forKey: .workedOnCellular) ?? false
    }

    var shortFingerprint: String {
        let tokens = rawLine.split(separator: " ")
        for token in tokens where token.count == 40 && token.allSatisfy({ $0.isHexDigit }) {
            return String(token.prefix(8)).uppercased()
        }
        return displayAddress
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

    var isConnected: Bool { if case .connected = self { return true }; return false }
    var isConnecting: Bool { if case .connecting = self { return true }; return false }

    var statusText: String {
        switch self {
        case .disconnected: return "Отключён"
        case .connecting(let p, _): return "Подключение \(p)%"
        case .connected: return "Подключён"
        case .error: return "Ошибка сети"
        }
    }
}

struct TorSpeedTestResult: Equatable {
    let ttfbMs: Int
    let speedKBps: Double
    let testedAt: Date

    var formattedSpeed: String {
        if speedKBps >= 1024 {
            return String(format: "%.1f МБ/с", speedKBps / 1024.0)
        }
        return String(format: "%.0f КБ/с", speedKBps)
    }
}

// MARK: - Privacy / Per-Site Settings Models

enum AdBlockMode: String, CaseIterable, Codable, Identifiable {
    case off = "off"
    case standard = "standard"
    case premium = "premium"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "Выкл"
        case .standard: return "Стандарт"
        case .premium: return "Premium (Агрессивный)"
        }
    }
    var description: String {
        switch self {
        case .off: return "Реклама и попапы не блокируются."
        case .standard: return "Блокирует трекеры, аналитику и известные рекламные сети."
        case .premium: return "Как AdBlock Premium: режет баннеры, скрытые оверлеи Play, попандеры и авто-переходы."
        }
    }
}

enum CookieBannerMode: String, CaseIterable, Codable, Identifiable {
    case off = "off"
    case relaxed = "relaxed"
    case strict = "strict"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "Выкл"
        case .relaxed: return "Ослабить"
        case .strict: return "Скрывать всё"
        }
    }
}

struct ReadingListItem: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    var urlString: String
    var scrollProgress: Double = 0
    var savedAt: Date = Date()

    var hostDisplay: String {
        URL(string: urlString)?.host?.replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression) ?? urlString
    }
}

enum SitePermissionPolicy: String, Codable, CaseIterable, Identifiable {
    case ask = "ask"
    case allow = "allow"
    case deny = "deny"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .ask: return "Спрашивать"
        case .allow: return "Разрешить"
        case .deny: return "Запретить"
        }
    }
}

struct SitePreference: Codable, Hashable {
    var host: String
    var allowJavaScript: Bool = true
    var adBlockOverride: AdBlockMode? = nil
    var cookieModeOverride: CookieBannerMode? = nil
    var desktopMode: Bool? = nil
    var antiRedirectEnabled: Bool = true
    var pageZoom: Double? = nil
    var autoReaderMode: Bool = false
    var autoTranslateRU: Bool = false
    var blockAutoplay: Bool? = nil
    var cameraPermission: SitePermissionPolicy = .ask
    var microphonePermission: SitePermissionPolicy = .ask
    var geolocationPermission: SitePermissionPolicy = .deny
    var externalAppsPolicy: SitePermissionPolicy = .ask
    var downloadsPolicy: SitePermissionPolicy = .ask

    init(
        host: String,
        allowJavaScript: Bool = true,
        adBlockOverride: AdBlockMode? = nil,
        cookieModeOverride: CookieBannerMode? = nil,
        desktopMode: Bool? = nil,
        antiRedirectEnabled: Bool = true,
        pageZoom: Double? = nil,
        autoReaderMode: Bool = false,
        autoTranslateRU: Bool = false,
        blockAutoplay: Bool? = nil,
        cameraPermission: SitePermissionPolicy = .ask,
        microphonePermission: SitePermissionPolicy = .ask,
        geolocationPermission: SitePermissionPolicy = .deny,
        externalAppsPolicy: SitePermissionPolicy = .ask,
        downloadsPolicy: SitePermissionPolicy = .ask
    ) {
        self.host = host
        self.allowJavaScript = allowJavaScript
        self.adBlockOverride = adBlockOverride
        self.cookieModeOverride = cookieModeOverride
        self.desktopMode = desktopMode
        self.antiRedirectEnabled = antiRedirectEnabled
        self.pageZoom = pageZoom
        self.autoReaderMode = autoReaderMode
        self.autoTranslateRU = autoTranslateRU
        self.blockAutoplay = blockAutoplay
        self.cameraPermission = cameraPermission
        self.microphonePermission = microphonePermission
        self.geolocationPermission = geolocationPermission
        self.externalAppsPolicy = externalAppsPolicy
        self.downloadsPolicy = downloadsPolicy
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        host = try c.decode(String.self, forKey: .host)
        allowJavaScript = try c.decodeIfPresent(Bool.self, forKey: .allowJavaScript) ?? true
        adBlockOverride = try c.decodeIfPresent(AdBlockMode.self, forKey: .adBlockOverride)
        cookieModeOverride = try c.decodeIfPresent(CookieBannerMode.self, forKey: .cookieModeOverride)
        desktopMode = try c.decodeIfPresent(Bool.self, forKey: .desktopMode)
        antiRedirectEnabled = try c.decodeIfPresent(Bool.self, forKey: .antiRedirectEnabled) ?? true
        pageZoom = try c.decodeIfPresent(Double.self, forKey: .pageZoom)
        autoReaderMode = try c.decodeIfPresent(Bool.self, forKey: .autoReaderMode) ?? false
        autoTranslateRU = try c.decodeIfPresent(Bool.self, forKey: .autoTranslateRU) ?? false
        blockAutoplay = try c.decodeIfPresent(Bool.self, forKey: .blockAutoplay)
        cameraPermission = try c.decodeIfPresent(SitePermissionPolicy.self, forKey: .cameraPermission) ?? .ask
        microphonePermission = try c.decodeIfPresent(SitePermissionPolicy.self, forKey: .microphonePermission) ?? .ask
        geolocationPermission = try c.decodeIfPresent(SitePermissionPolicy.self, forKey: .geolocationPermission) ?? .deny
        externalAppsPolicy = try c.decodeIfPresent(SitePermissionPolicy.self, forKey: .externalAppsPolicy) ?? .ask
        downloadsPolicy = try c.decodeIfPresent(SitePermissionPolicy.self, forKey: .downloadsPolicy) ?? .ask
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

struct VaultTag: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var colorHex: String

    static let defaults: [VaultTag] = [
        VaultTag(name: "Любимое", colorHex: "FBBF24"),
        VaultTag(name: "Онгоинг", colorHex: "60A5FA"),
        VaultTag(name: "4K", colorHex: "34D399"),
        VaultTag(name: "3D", colorHex: "C084FC")
    ]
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
    var tagIDs: [UUID] = []
    var scrollProgress: Double = 0
    var note: String = ""

    init(
        id: UUID = UUID(),
        scope: TabScope,
        title: String,
        urlString: String?,
        createdAt: Date = Date(),
        lastAccessedAt: Date = Date(),
        isPinned: Bool = false,
        isFavoriteInVault: Bool = false,
        desktopMode: Bool = false,
        mediaType: VaultMediaType = .auto,
        collectionID: UUID? = nil,
        tagIDs: [UUID] = [],
        scrollProgress: Double = 0,
        note: String = ""
    ) {
        self.id = id; self.scope = scope; self.title = title; self.urlString = urlString
        self.createdAt = createdAt; self.lastAccessedAt = lastAccessedAt; self.isPinned = isPinned
        self.isFavoriteInVault = isFavoriteInVault; self.desktopMode = desktopMode
        self.mediaType = mediaType; self.collectionID = collectionID; self.tagIDs = tagIDs
        self.scrollProgress = scrollProgress; self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        scope = try c.decode(TabScope.self, forKey: .scope)
        title = try c.decode(String.self, forKey: .title)
        urlString = try c.decodeIfPresent(String.self, forKey: .urlString)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        lastAccessedAt = try c.decodeIfPresent(Date.self, forKey: .lastAccessedAt) ?? Date()
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        isFavoriteInVault = try c.decodeIfPresent(Bool.self, forKey: .isFavoriteInVault) ?? false
        desktopMode = try c.decodeIfPresent(Bool.self, forKey: .desktopMode) ?? false
        mediaType = try c.decodeIfPresent(VaultMediaType.self, forKey: .mediaType) ?? .auto
        collectionID = try c.decodeIfPresent(UUID.self, forKey: .collectionID)
        tagIDs = try c.decodeIfPresent([UUID].self, forKey: .tagIDs) ?? []
        scrollProgress = try c.decodeIfPresent(Double.self, forKey: .scrollProgress) ?? 0
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }

    var url: URL? {
        guard let urlString, !urlString.isEmpty else { return nil }
        return URL(string: urlString)
    }

    var hostDisplay: String {
        guard let host = url?.host, !host.isEmpty else { return "Начальная страница" }
        return host.replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
    }

    var isOnion: Bool { url?.host?.hasSuffix(".onion") == true }

    var resolvedMediaType: VaultMediaType {
        if mediaType != .auto { return mediaType }
        let hay = "\(urlString ?? "") \(title)".lowercased()
        let videoKeys = ["video", "watch", "tube", "hub", "stream", "mp4", "m3u8", "xhamster", "xnxx", "xvideos", "pornhub", "spank", "видео", "смотреть", "ролик", "clip", "reel"]
        if videoKeys.contains(where: { hay.contains($0) }) { return .video }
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

// MARK: - 3-Mode Theme, Wallpapers & Disguise Icons

enum AppThemeMode: String, CaseIterable, Codable, Identifiable {
    case light = "light"
    case dark = "dark"
    case oled = "oled"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .light: return "Светлая"
        case .dark: return "Тёмная"
        case .oled: return "OLED"
        }
    }
    var systemImage: String {
        switch self {
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        case .oled: return "circle.fill"
        }
    }
}

enum WallpaperOption: String, CaseIterable, Codable, Identifiable {
    case titanium = "WallpaperTitanium"
    case obsidian = "WallpaperObsidian"
    case carbon = "WallpaperCarbon"
    case abyss = "WallpaperAbyss"
    case prismDark = "WallpaperPrismDark"
    case deepEmerald = "WallpaperDeepEmerald"
    case cyberAurora = "WallpaperCyberAurora"
    case velvetAmethyst = "WallpaperVelvetAmethyst"
    case graphiteDune = "WallpaperGraphiteDune"
    case cobaltGlass = "WallpaperCobaltGlass"
    case silverMist = "WallpaperSilverMist"
    case customPhoto = "custom_photo"
    case pureBlack = "pure_black"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .titanium: return "Titanium"
        case .obsidian: return "Obsidian Silk"
        case .carbon: return "Carbon Facets"
        case .abyss: return "Abyss Glass"
        case .prismDark: return "Prism Dark"
        case .deepEmerald: return "Deep Emerald"
        case .cyberAurora: return "Emerald Aurora"
        case .velvetAmethyst: return "Velvet Amethyst"
        case .graphiteDune: return "Graphite Dune"
        case .cobaltGlass: return "Cobalt Glass"
        case .silverMist: return "Silver Mist"
        case .customPhoto: return "Из Фото"
        case .pureBlack: return "Чистый цвет"
        }
    }
    var subtitle: String {
        switch self {
        case .titanium: return "Тёмный титан"
        case .obsidian: return "Матовый шёлк"
        case .carbon: return "Анодированный"
        case .abyss: return "Сапфировая грань"
        case .prismDark: return "Оптическая призма"
        case .deepEmerald: return "Тёмный изумруд"
        case .cyberAurora: return "Северное сияние"
        case .velvetAmethyst: return "Аметистовый шёлк"
        case .graphiteDune: return "Графитовая дюна"
        case .cobaltGlass: return "Кобальтовое стекло"
        case .silverMist: return "Для светлой темы"
        case .customPhoto: return "Свои обои"
        case .pureBlack: return "#000000 / #F5F5F7"
        }
    }
}

enum AppAccentPalette: String, CaseIterable, Codable, Identifiable {
    case titanium = "titanium"
    case emerald = "emerald"
    case amethyst = "amethyst"
    case iceBlue = "ice_blue"
    case iosBlue = "ios_blue"
    case cyan = "cyan"
    case rose = "rose"
    case amber = "amber"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .titanium: return "Титан"
        case .emerald: return "Изумруд"
        case .amethyst: return "Аметист"
        case .iceBlue: return "Ледяной"
        case .iosBlue: return "Синий"
        case .cyan: return "Бирюза"
        case .rose: return "Роза"
        case .amber: return "Янтарь"
        }
    }
    var color: Color {
        switch self {
        case .titanium: return Color(hex: "D1D5DB")
        case .emerald: return Color(hex: "34D399")
        case .amethyst: return Color(hex: "A78BFA")
        case .iceBlue: return Color(hex: "60A5FA")
        case .iosBlue: return Color(hex: "0A84FF")
        case .cyan: return Color(hex: "32ADE6")
        case .rose: return Color(hex: "FF375F")
        case .amber: return Color(hex: "FBBF24")
        }
    }
}

enum AlternateIconChoice: String, CaseIterable, Codable, Identifiable {
    case obsidian = "obsidian"
    case titanium = "AppIconTitanium"
    case emerald = "AppIconEmerald"
    case amethyst = "AppIconAmethyst"
    case calculator = "AppIconCalculator"
    case notes = "AppIconNotes"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .obsidian: return "Obsidian"
        case .titanium: return "Titanium"
        case .emerald: return "Emerald"
        case .amethyst: return "Amethyst"
        case .calculator: return "Калькулятор"
        case .notes: return "Заметки"
        }
    }
    var previewAsset: String {
        switch self {
        case .obsidian: return "IconPreviewObsidian"
        case .titanium: return "IconPreviewTitanium"
        case .emerald: return "IconPreviewEmerald"
        case .amethyst: return "IconPreviewAmethyst"
        case .calculator: return "IconPreviewCalculator"
        case .notes: return "IconPreviewNotes"
        }
    }
    var isDisguise: Bool { self == .calculator || self == .notes }
    var systemAlternateName: String? { self == .obsidian ? nil : rawValue }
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
        case .standard: return "Полная совместимость, блокировка рекламы и трекеров."
        case .strict: return "Запрет всплывающих окон, усиленная защита и анти-редирект."
        case .paranoid: return "Отключает JavaScript — максимум анонимности в .onion."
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
    var title: String { self == .grid ? "Плитка" : "Список" }
}

enum TranslationLanguage: String, CaseIterable, Codable, Identifiable {
    case ru = "ru"
    case en = "en"
    case uk = "uk"
    case de = "de"
    case es = "es"

    var id: String { rawValue }
    var shortCode: String { rawValue.uppercased() }
    var title: String {
        switch self {
        case .ru: return "Русский"
        case .en: return "English"
        case .uk: return "Українська"
        case .de: return "Deutsch"
        case .es: return "Español"
        }
    }
    var translateActionTitle: String {
        switch self {
        case .ru: return "Перевести на русский"
        case .en: return "Translate to English"
        case .uk: return "Перекласти українською"
        case .de: return "Auf Deutsch übersetzen"
        case .es: return "Traducir al español"
        }
    }
}

enum ToastStyle { case info, success, warning, error }

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let systemImage: String
    var style: ToastStyle = .info
}

// MARK: - Universal Video Sniffer & Downloader Model

enum VideoStreamFormat: String, Codable {
    case mp4 = "MP4"
    case hls = "HLS"
    case webm = "WebM"
    case mov = "MOV"
    case m4v = "M4V"

    var fileExtension: String {
        switch self {
        case .mp4: return "mp4"
        case .hls: return "ts"
        case .webm: return "webm"
        case .mov: return "mov"
        case .m4v: return "m4v"
        }
    }
}

struct DetectedVideoItem: Identifiable, Hashable {
    let id: String
    let urlString: String
    var title: String
    var format: VideoStreamFormat
    var qualityHint: String
    var pageHost: String
    var isDRM: Bool = false

    var url: URL? { URL(string: urlString) }
}
