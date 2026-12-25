import Foundation
import Combine
import UIKit

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults = UserDefaults.standard

    // MARK: - Language & Disguise
    @Published var language: AppLanguage { didSet { save(language.rawValue, "language") } }
    @Published var disguiseLabel: String { didSet { save(disguiseLabel, "disguiseLabel") } }

    // MARK: - Tor & Network
    @Published var torMode: TorMode { didSet { save(torMode.rawValue, "torMode") } }
    @Published var autoConnectTor: Bool { didSet { save(autoConnectTor, "autoConnectTor") } }
    @Published var autoFailoverBridges: Bool { didSet { save(autoFailoverBridges, "autoFailoverBridges") } }
    @Published var failClosedKillSwitch: Bool { didSet { save(failClosedKillSwitch, "failClosedKillSwitch") } }
    @Published var liveActivityEnabled: Bool { didSet { save(liveActivityEnabled, "liveActivityEnabled") } }
    @Published var exitCountryCode: String { didSet { save(exitCountryCode, "exitCountryCode") } }
    @Published var excludeCountries: String { didSet { save(excludeCountries, "excludeCountries") } }
    @Published var customSocksHost: String { didSet { save(customSocksHost, "customSocksHost") } }
    @Published var customSocksPort: String { didSet { save(customSocksPort, "customSocksPort") } }
    @Published var customSocksUsername: String { didSet { save(customSocksUsername, "customSocksUsername") } }
    @Published var customSocksPassword: String { didSet { save(customSocksPassword, "customSocksPassword") } }
    @Published var bridgeFeedURL: String { didSet { save(bridgeFeedURL, "bridgeFeedURL") } }
    @Published var autoUpdateBridges: Bool { didSet { save(autoUpdateBridges, "autoUpdateBridges") } }
    @Published var preferObfs4OverWebTunnel: Bool { didSet { save(preferObfs4OverWebTunnel, "preferObfs4OverWebTunnel") } }

    // MARK: - Browser General & Gestures
    @Published var defaultSearchEngine: SearchEngine { didSet { save(defaultSearchEngine.rawValue, "defaultSearchEngine") } }
    @Published var autoHideBarOnScroll: Bool { didSet { save(autoHideBarOnScroll, "autoHideBarOnScroll") } }
    @Published var pullToRefreshEnabled: Bool { didSet { save(pullToRefreshEnabled, "pullToRefreshEnabled") } }
    @Published var swipeBarSwitchesTabs: Bool { didSet { save(swipeBarSwitchesTabs, "swipeBarSwitchesTabs") } }
    @Published var defaultDesktopMode: Bool { didSet { save(defaultDesktopMode, "defaultDesktopMode") } }
    @Published var restoreLastSession: Bool { didSet { save(restoreLastSession, "restoreLastSession") } }
    @Published var panicShakeEnabled: Bool { didSet { save(panicShakeEnabled, "panicShakeEnabled") } }
    @Published var doubleTapPanicAction: Bool { didSet { save(doubleTapPanicAction, "doubleTapPanicAction") } }

    // MARK: - Vault (porno)
    @Published var vaultName: String { didSet { save(vaultName, "vaultName") } }
    @Published var vaultFaceIDEnabled: Bool { didSet { save(vaultFaceIDEnabled, "vaultFaceIDEnabled") } }
    @Published var vaultAutoLockTimeout: AutoLockTimeout { didSet { save(vaultAutoLockTimeout.rawValue, "vaultAutoLockTimeout") } }
    @Published var vaultPersistCookies: Bool { didSet { save(vaultPersistCookies, "vaultPersistCookies") } }
    @Published var vaultViewStyle: VaultViewStyle { didSet { save(vaultViewStyle.rawValue, "vaultViewStyle") } }
    @Published var vaultBlurPreviews: Bool { didSet { save(vaultBlurPreviews, "vaultBlurPreviews") } }
    @Published var appSwitcherPrivacyBlur: Bool { didSet { save(appSwitcherPrivacyBlur, "appSwitcherPrivacyBlur") } }

    // MARK: - Privacy, AdBlock Premium, Cookie Blocker & Per-Site Overrides
    @Published var adBlockMode: AdBlockMode { didSet { save(adBlockMode.rawValue, "adBlockMode") } }
    @Published var antiRedirectEnabled: Bool { didSet { save(antiRedirectEnabled, "antiRedirectEnabled") } }
    @Published var cookieBannerMode: CookieBannerMode { didSet { save(cookieBannerMode.rawValue, "cookieBannerMode") } }
    @Published var securityLevel: SecurityLevel { didSet { save(securityLevel.rawValue, "securityLevel") } }
    @Published var confirmExternalApps: Bool { didSet { save(confirmExternalApps, "confirmExternalApps") } }
    @Published var blockPopups: Bool { didSet { save(blockPopups, "blockPopups") } }
    @Published var randomizeUserAgent: Bool { didSet { save(randomizeUserAgent, "randomizeUserAgent") } }
    @Published var saveHistory: Bool { didSet { save(saveHistory, "saveHistory") } }
    @Published var sitePreferences: [String: SitePreference] {
        didSet {
            if let data = try? JSONEncoder().encode(sitePreferences) {
                defaults.set(data, forKey: "sitePreferences")
            }
        }
    }

    // MARK: - Theme (Light / Dark / OLED), Wallpaper, Gyro & Personalization
    @Published var themeMode: AppThemeMode {
        didSet {
            save(themeMode.rawValue, "themeMode")
            pureOLEDBlack = (themeMode == .oled)
        }
    }
    @Published var pureOLEDBlack: Bool { didSet { save(pureOLEDBlack, "pureOLEDBlack") } }
    @Published var highContrastText: Bool { didSet { save(highContrastText, "highContrastText") } }
    @Published var accentPalette: AppAccentPalette { didSet { save(accentPalette.rawValue, "accentPalette") } }
    @Published var wallpaper: WallpaperOption { didSet { save(wallpaper.rawValue, "wallpaper") } }
    @Published var customWallpaperPath: String { didSet { save(customWallpaperPath, "customWallpaperPath") } }
    @Published var wallpaperOpacity: Double { didSet { save(wallpaperOpacity, "wallpaperOpacity") } }
    @Published var glassOpacity: Double { didSet { save(glassOpacity, "glassOpacity") } }
    @Published var gyroParallaxEnabled: Bool { didSet { save(gyroParallaxEnabled, "gyroParallaxEnabled") } }
    @Published var forceDarkWebsites: Bool { didSet { save(forceDarkWebsites, "forceDarkWebsites") } }
    @Published var comicBrightnessDimmer: Double { didSet { save(comicBrightnessDimmer, "comicBrightnessDimmer") } }
    @Published var selectedAppIcon: AlternateIconChoice { didSet { save(selectedAppIcon.rawValue, "selectedAppIcon") } }
    @Published var hapticsEnabled: Bool { didSet { save(hapticsEnabled, "hapticsEnabled") } }
    @Published var reducedMotionOverride: Bool { didSet { save(reducedMotionOverride, "reducedMotionOverride") } }
    @Published var showTorReportCard: Bool { didSet { save(showTorReportCard, "showTorReportCard") } }
    @Published var videoHUDEnabled: Bool { didSet { save(videoHUDEnabled, "videoHUDEnabled") } }

    // MARK: - Metrics
    @Published var totalBlockedTrackers: Int { didSet { save(totalBlockedTrackers, "totalBlockedTrackers") } }
    @Published var totalBlockedRedirects: Int { didSet { save(totalBlockedRedirects, "totalBlockedRedirects") } }

    private init() {
        defaults.register(defaults: [
            "language": AppLanguage.ru.rawValue,
            "disguiseLabel": "DarkOnion",
            "torMode": TorMode.auto.rawValue,
            "autoConnectTor": false,
            "autoFailoverBridges": true,
            "failClosedKillSwitch": false,
            "liveActivityEnabled": true,
            "exitCountryCode": "",
            "excludeCountries": "",
            "customSocksHost": "127.0.0.1",
            "customSocksPort": "9050",
            "customSocksUsername": "",
            "customSocksPassword": "",
            "bridgeFeedURL": "",
            "autoUpdateBridges": true,
            "preferObfs4OverWebTunnel": true,
            "defaultSearchEngine": SearchEngine.duckDuckGoOnion.rawValue,
            "autoHideBarOnScroll": true,
            "pullToRefreshEnabled": true,
            "swipeBarSwitchesTabs": true,
            "defaultDesktopMode": false,
            "restoreLastSession": true,
            "panicShakeEnabled": true,
            "doubleTapPanicAction": false,
            "vaultName": "porno",
            "vaultFaceIDEnabled": true,
            "vaultAutoLockTimeout": AutoLockTimeout.immediate.rawValue,
            "vaultPersistCookies": true,
            "vaultViewStyle": VaultViewStyle.grid.rawValue,
            "vaultBlurPreviews": false,
            "appSwitcherPrivacyBlur": true,
            "adBlockMode": AdBlockMode.premium.rawValue,
            "antiRedirectEnabled": true,
            "cookieBannerMode": CookieBannerMode.strict.rawValue,
            "securityLevel": SecurityLevel.standard.rawValue,
            "confirmExternalApps": true,
            "blockPopups": true,
            "randomizeUserAgent": false,
            "saveHistory": true,
            "themeMode": AppThemeMode.oled.rawValue,
            "pureOLEDBlack": true,
            "highContrastText": true,
            "accentPalette": AppAccentPalette.titanium.rawValue,
            "wallpaper": WallpaperOption.titanium.rawValue,
            "customWallpaperPath": "",
            "wallpaperOpacity": 0.92,
            "glassOpacity": 0.56,
            "gyroParallaxEnabled": true,
            "forceDarkWebsites": false,
            "comicBrightnessDimmer": 0.0,
            "selectedAppIcon": AlternateIconChoice.obsidian.rawValue,
            "hapticsEnabled": true,
            "reducedMotionOverride": false,
            "showTorReportCard": true,
            "videoHUDEnabled": true,
            "totalBlockedTrackers": 0,
            "totalBlockedRedirects": 0
        ])

        language = AppLanguage(rawValue: defaults.string(forKey: "language") ?? "") ?? .ru
        disguiseLabel = defaults.string(forKey: "disguiseLabel") ?? "DarkOnion"
        torMode = TorMode(rawValue: defaults.string(forKey: "torMode") ?? "") ?? .auto
        autoConnectTor = defaults.bool(forKey: "autoConnectTor")
        autoFailoverBridges = defaults.bool(forKey: "autoFailoverBridges")
        failClosedKillSwitch = defaults.bool(forKey: "failClosedKillSwitch")
        liveActivityEnabled = defaults.bool(forKey: "liveActivityEnabled")
        exitCountryCode = defaults.string(forKey: "exitCountryCode") ?? ""
        excludeCountries = defaults.string(forKey: "excludeCountries") ?? ""
        customSocksHost = defaults.string(forKey: "customSocksHost") ?? "127.0.0.1"
        customSocksPort = defaults.string(forKey: "customSocksPort") ?? "9050"
        customSocksUsername = defaults.string(forKey: "customSocksUsername") ?? ""
        customSocksPassword = defaults.string(forKey: "customSocksPassword") ?? ""
        bridgeFeedURL = defaults.string(forKey: "bridgeFeedURL") ?? ""
        autoUpdateBridges = defaults.bool(forKey: "autoUpdateBridges")
        preferObfs4OverWebTunnel = defaults.bool(forKey: "preferObfs4OverWebTunnel")

        defaultSearchEngine = SearchEngine(rawValue: defaults.string(forKey: "defaultSearchEngine") ?? "") ?? .duckDuckGoOnion
        autoHideBarOnScroll = defaults.bool(forKey: "autoHideBarOnScroll")
        pullToRefreshEnabled = defaults.bool(forKey: "pullToRefreshEnabled")
        swipeBarSwitchesTabs = defaults.bool(forKey: "swipeBarSwitchesTabs")
        defaultDesktopMode = defaults.bool(forKey: "defaultDesktopMode")
        restoreLastSession = defaults.bool(forKey: "restoreLastSession")
        panicShakeEnabled = defaults.bool(forKey: "panicShakeEnabled")
        doubleTapPanicAction = defaults.bool(forKey: "doubleTapPanicAction")

        let storedVaultName = defaults.string(forKey: "vaultName")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        vaultName = storedVaultName.isEmpty ? "porno" : storedVaultName
        vaultFaceIDEnabled = defaults.bool(forKey: "vaultFaceIDEnabled")
        vaultAutoLockTimeout = AutoLockTimeout(rawValue: defaults.integer(forKey: "vaultAutoLockTimeout")) ?? .immediate
        vaultPersistCookies = defaults.bool(forKey: "vaultPersistCookies")
        vaultViewStyle = VaultViewStyle(rawValue: defaults.string(forKey: "vaultViewStyle") ?? "") ?? .grid
        vaultBlurPreviews = defaults.bool(forKey: "vaultBlurPreviews")
        appSwitcherPrivacyBlur = defaults.bool(forKey: "appSwitcherPrivacyBlur")

        adBlockMode = AdBlockMode(rawValue: defaults.string(forKey: "adBlockMode") ?? "") ?? .premium
        antiRedirectEnabled = defaults.bool(forKey: "antiRedirectEnabled")
        cookieBannerMode = CookieBannerMode(rawValue: defaults.string(forKey: "cookieBannerMode") ?? "") ?? .strict
        securityLevel = SecurityLevel(rawValue: defaults.string(forKey: "securityLevel") ?? "") ?? .standard
        confirmExternalApps = defaults.bool(forKey: "confirmExternalApps")
        blockPopups = defaults.bool(forKey: "blockPopups")
        randomizeUserAgent = defaults.bool(forKey: "randomizeUserAgent")
        saveHistory = defaults.bool(forKey: "saveHistory")
        if let data = defaults.data(forKey: "sitePreferences"),
           let decoded = try? JSONDecoder().decode([String: SitePreference].self, from: data) {
            sitePreferences = decoded
        } else {
            sitePreferences = [:]
        }

        themeMode = AppThemeMode(rawValue: defaults.string(forKey: "themeMode") ?? "") ?? .oled
        pureOLEDBlack = (themeMode == .oled)
        highContrastText = defaults.bool(forKey: "highContrastText")
        accentPalette = AppAccentPalette(rawValue: defaults.string(forKey: "accentPalette") ?? "") ?? .titanium
        wallpaper = WallpaperOption(rawValue: defaults.string(forKey: "wallpaper") ?? "") ?? .titanium
        customWallpaperPath = defaults.string(forKey: "customWallpaperPath") ?? ""
        wallpaperOpacity = defaults.double(forKey: "wallpaperOpacity")
        glassOpacity = defaults.double(forKey: "glassOpacity")
        gyroParallaxEnabled = defaults.bool(forKey: "gyroParallaxEnabled")
        forceDarkWebsites = defaults.bool(forKey: "forceDarkWebsites")
        comicBrightnessDimmer = defaults.double(forKey: "comicBrightnessDimmer")
        selectedAppIcon = AlternateIconChoice(rawValue: defaults.string(forKey: "selectedAppIcon") ?? "") ?? .obsidian
        hapticsEnabled = defaults.bool(forKey: "hapticsEnabled")
        reducedMotionOverride = defaults.bool(forKey: "reducedMotionOverride")
        showTorReportCard = defaults.bool(forKey: "showTorReportCard")
        videoHUDEnabled = defaults.bool(forKey: "videoHUDEnabled")
        totalBlockedTrackers = defaults.integer(forKey: "totalBlockedTrackers")
        totalBlockedRedirects = defaults.integer(forKey: "totalBlockedRedirects")
    }

    var contentBlockerEnabled: Bool {
        get { adBlockMode != .off }
        set { adBlockMode = newValue ? .premium : .off }
    }

    var effectiveVaultName: String {
        let trimmed = vaultName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "porno" : trimmed
    }

    var effectiveDisguiseLabel: String {
        let trimmed = disguiseLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "DarkOnion" : trimmed
    }

    func preference(for host: String?) -> SitePreference {
        guard let key = normalizedHost(host) else {
            return SitePreference(host: "")
        }
        return sitePreferences[key] ?? SitePreference(host: key)
    }

    func setPreference(_ pref: SitePreference) {
        guard let key = normalizedHost(pref.host) else { return }
        sitePreferences[key] = pref
    }

    func effectiveAdBlockMode(for host: String?) -> AdBlockMode {
        preference(for: host).adBlockOverride ?? adBlockMode
    }

    func effectiveCookieMode(for host: String?) -> CookieBannerMode {
        preference(for: host).cookieModeOverride ?? cookieBannerMode
    }

    private func normalizedHost(_ host: String?) -> String? {
        guard let h = host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !h.isEmpty else { return nil }
        return h.replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
    }

    func applyAlternateIcon(_ choice: AlternateIconChoice, completion: ((Error?) -> Void)? = nil) {
        selectedAppIcon = choice
        if choice == .calculator { disguiseLabel = "Калькулятор" }
        else if choice == .notes { disguiseLabel = "Заметки" }
        else if disguiseLabel == "Калькулятор" || disguiseLabel == "Заметки" { disguiseLabel = "DarkOnion" }
        guard UIApplication.shared.supportsAlternateIcons else {
            completion?(nil)
            return
        }
        UIApplication.shared.setAlternateIconName(choice.systemAlternateName) { error in
            DispatchQueue.main.async { completion?(error) }
        }
    }

    var parsedCustomSocksPort: UInt16? {
        guard let port = UInt16(customSocksPort.trimmingCharacters(in: .whitespaces)), port > 0 else { return nil }
        return port
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }
}
