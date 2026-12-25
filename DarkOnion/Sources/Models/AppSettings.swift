import Foundation
import Combine
import UIKit

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults = UserDefaults.standard

    // MARK: - Tor & Network
    @Published var torMode: TorMode { didSet { save(torMode.rawValue, "torMode") } }
    @Published var autoConnectTor: Bool { didSet { save(autoConnectTor, "autoConnectTor") } }
    @Published var failClosedKillSwitch: Bool { didSet { save(failClosedKillSwitch, "failClosedKillSwitch") } }
    @Published var exitCountryCode: String { didSet { save(exitCountryCode, "exitCountryCode") } }
    @Published var customSocksHost: String { didSet { save(customSocksHost, "customSocksHost") } }
    @Published var customSocksPort: String { didSet { save(customSocksPort, "customSocksPort") } }
    @Published var customSocksUsername: String { didSet { save(customSocksUsername, "customSocksUsername") } }
    @Published var customSocksPassword: String { didSet { save(customSocksPassword, "customSocksPassword") } }
    @Published var bridgeFeedURL: String { didSet { save(bridgeFeedURL, "bridgeFeedURL") } }
    @Published var autoUpdateBridges: Bool { didSet { save(autoUpdateBridges, "autoUpdateBridges") } }
    @Published var preferObfs4OverWebTunnel: Bool { didSet { save(preferObfs4OverWebTunnel, "preferObfs4OverWebTunnel") } }

    // MARK: - Browser General
    @Published var defaultSearchEngine: SearchEngine { didSet { save(defaultSearchEngine.rawValue, "defaultSearchEngine") } }
    @Published var autoHideBarOnScroll: Bool { didSet { save(autoHideBarOnScroll, "autoHideBarOnScroll") } }
    @Published var pullToRefreshEnabled: Bool { didSet { save(pullToRefreshEnabled, "pullToRefreshEnabled") } }
    @Published var swipeBarSwitchesTabs: Bool { didSet { save(swipeBarSwitchesTabs, "swipeBarSwitchesTabs") } }
    @Published var defaultDesktopMode: Bool { didSet { save(defaultDesktopMode, "defaultDesktopMode") } }
    @Published var restoreLastSession: Bool { didSet { save(restoreLastSession, "restoreLastSession") } }
    @Published var doubleTapPanicAction: Bool { didSet { save(doubleTapPanicAction, "doubleTapPanicAction") } }

    // MARK: - Vault (porno)
    @Published var vaultName: String { didSet { save(vaultName, "vaultName") } }
    @Published var vaultFaceIDEnabled: Bool { didSet { save(vaultFaceIDEnabled, "vaultFaceIDEnabled") } }
    @Published var vaultAutoLockTimeout: AutoLockTimeout { didSet { save(vaultAutoLockTimeout.rawValue, "vaultAutoLockTimeout") } }
    @Published var vaultPersistCookies: Bool { didSet { save(vaultPersistCookies, "vaultPersistCookies") } }
    @Published var vaultViewStyle: VaultViewStyle { didSet { save(vaultViewStyle.rawValue, "vaultViewStyle") } }
    @Published var vaultBlurPreviews: Bool { didSet { save(vaultBlurPreviews, "vaultBlurPreviews") } }
    @Published var appSwitcherPrivacyBlur: Bool { didSet { save(appSwitcherPrivacyBlur, "appSwitcherPrivacyBlur") } }

    // MARK: - Privacy & Security
    @Published var contentBlockerEnabled: Bool { didSet { save(contentBlockerEnabled, "contentBlockerEnabled") } }
    @Published var securityLevel: SecurityLevel { didSet { save(securityLevel.rawValue, "securityLevel") } }
    @Published var confirmExternalApps: Bool { didSet { save(confirmExternalApps, "confirmExternalApps") } }
    @Published var blockPopups: Bool { didSet { save(blockPopups, "blockPopups") } }
    @Published var randomizeUserAgent: Bool { didSet { save(randomizeUserAgent, "randomizeUserAgent") } }
    @Published var saveHistory: Bool { didSet { save(saveHistory, "saveHistory") } }

    // MARK: - OLED & Personalization
    @Published var pureOLEDBlack: Bool { didSet { save(pureOLEDBlack, "pureOLEDBlack") } }
    @Published var highContrastText: Bool { didSet { save(highContrastText, "highContrastText") } }
    @Published var accentPalette: AppAccentPalette { didSet { save(accentPalette.rawValue, "accentPalette") } }
    @Published var wallpaper: WallpaperOption { didSet { save(wallpaper.rawValue, "wallpaper") } }
    @Published var wallpaperOpacity: Double { didSet { save(wallpaperOpacity, "wallpaperOpacity") } }
    @Published var glassOpacity: Double { didSet { save(glassOpacity, "glassOpacity") } }
    @Published var forceDarkWebsites: Bool { didSet { save(forceDarkWebsites, "forceDarkWebsites") } }
    @Published var comicBrightnessDimmer: Double { didSet { save(comicBrightnessDimmer, "comicBrightnessDimmer") } }
    @Published var selectedAppIcon: AlternateIconChoice { didSet { save(selectedAppIcon.rawValue, "selectedAppIcon") } }
    @Published var hapticsEnabled: Bool { didSet { save(hapticsEnabled, "hapticsEnabled") } }
    @Published var reducedMotionOverride: Bool { didSet { save(reducedMotionOverride, "reducedMotionOverride") } }
    @Published var showTorReportCard: Bool { didSet { save(showTorReportCard, "showTorReportCard") } }

    // MARK: - Metrics
    @Published var totalBlockedTrackers: Int { didSet { save(totalBlockedTrackers, "totalBlockedTrackers") } }

    private init() {
        defaults.register(defaults: [
            "torMode": TorMode.auto.rawValue,
            "autoConnectTor": true,
            "failClosedKillSwitch": true,
            "exitCountryCode": "",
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
            "doubleTapPanicAction": false,
            "vaultName": "porno",
            "vaultFaceIDEnabled": true,
            "vaultAutoLockTimeout": AutoLockTimeout.immediate.rawValue,
            "vaultPersistCookies": true,
            "vaultViewStyle": VaultViewStyle.grid.rawValue,
            "vaultBlurPreviews": false,
            "appSwitcherPrivacyBlur": true,
            "contentBlockerEnabled": true,
            "securityLevel": SecurityLevel.standard.rawValue,
            "confirmExternalApps": true,
            "blockPopups": true,
            "randomizeUserAgent": false,
            "saveHistory": true,
            "pureOLEDBlack": true,
            "highContrastText": true,
            "accentPalette": AppAccentPalette.titanium.rawValue,
            "wallpaper": WallpaperOption.titanium.rawValue,
            "wallpaperOpacity": 0.92,
            "glassOpacity": 0.56,
            "forceDarkWebsites": false,
            "comicBrightnessDimmer": 0.0,
            "selectedAppIcon": AlternateIconChoice.obsidian.rawValue,
            "hapticsEnabled": true,
            "reducedMotionOverride": false,
            "showTorReportCard": true,
            "totalBlockedTrackers": 0
        ])

        torMode = TorMode(rawValue: defaults.string(forKey: "torMode") ?? "") ?? .auto
        autoConnectTor = defaults.bool(forKey: "autoConnectTor")
        failClosedKillSwitch = defaults.bool(forKey: "failClosedKillSwitch")
        exitCountryCode = defaults.string(forKey: "exitCountryCode") ?? ""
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
        doubleTapPanicAction = defaults.bool(forKey: "doubleTapPanicAction")

        let storedVaultName = defaults.string(forKey: "vaultName")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        vaultName = storedVaultName.isEmpty ? "porno" : storedVaultName
        vaultFaceIDEnabled = defaults.bool(forKey: "vaultFaceIDEnabled")
        vaultAutoLockTimeout = AutoLockTimeout(rawValue: defaults.integer(forKey: "vaultAutoLockTimeout")) ?? .immediate
        vaultPersistCookies = defaults.bool(forKey: "vaultPersistCookies")
        vaultViewStyle = VaultViewStyle(rawValue: defaults.string(forKey: "vaultViewStyle") ?? "") ?? .grid
        vaultBlurPreviews = defaults.bool(forKey: "vaultBlurPreviews")
        appSwitcherPrivacyBlur = defaults.bool(forKey: "appSwitcherPrivacyBlur")

        contentBlockerEnabled = defaults.bool(forKey: "contentBlockerEnabled")
        securityLevel = SecurityLevel(rawValue: defaults.string(forKey: "securityLevel") ?? "") ?? .standard
        confirmExternalApps = defaults.bool(forKey: "confirmExternalApps")
        blockPopups = defaults.bool(forKey: "blockPopups")
        randomizeUserAgent = defaults.bool(forKey: "randomizeUserAgent")
        saveHistory = defaults.bool(forKey: "saveHistory")

        pureOLEDBlack = defaults.bool(forKey: "pureOLEDBlack")
        highContrastText = defaults.bool(forKey: "highContrastText")
        accentPalette = AppAccentPalette(rawValue: defaults.string(forKey: "accentPalette") ?? "") ?? .titanium
        wallpaper = WallpaperOption(rawValue: defaults.string(forKey: "wallpaper") ?? "") ?? .titanium
        wallpaperOpacity = defaults.double(forKey: "wallpaperOpacity")
        glassOpacity = defaults.double(forKey: "glassOpacity")
        forceDarkWebsites = defaults.bool(forKey: "forceDarkWebsites")
        comicBrightnessDimmer = defaults.double(forKey: "comicBrightnessDimmer")
        selectedAppIcon = AlternateIconChoice(rawValue: defaults.string(forKey: "selectedAppIcon") ?? "") ?? .obsidian
        hapticsEnabled = defaults.bool(forKey: "hapticsEnabled")
        reducedMotionOverride = defaults.bool(forKey: "reducedMotionOverride")
        showTorReportCard = defaults.bool(forKey: "showTorReportCard")
        totalBlockedTrackers = defaults.integer(forKey: "totalBlockedTrackers")
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }

    var effectiveVaultName: String {
        let trimmed = vaultName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "porno" : trimmed
    }

    func applyAlternateIcon(_ choice: AlternateIconChoice, completion: ((Error?) -> Void)? = nil) {
        selectedAppIcon = choice
        guard UIApplication.shared.supportsAlternateIcons else {
            completion?(nil)
            return
        }
        UIApplication.shared.setAlternateIconName(choice.systemAlternateName) { error in
            DispatchQueue.main.async {
                completion?(error)
            }
        }
    }

    var parsedCustomSocksPort: UInt16? {
        guard let port = UInt16(customSocksPort.trimmingCharacters(in: .whitespaces)), port > 0 else {
            return nil
        }
        return port
    }
}
