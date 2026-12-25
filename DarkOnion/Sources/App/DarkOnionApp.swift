import SwiftUI

@main
struct DarkOnionApp: App {
    @StateObject private var settings = AppSettings.shared
    @StateObject private var tor = TorManager.shared
    @StateObject private var bridgeStore = BridgeStore.shared
    @StateObject private var browser = BrowserStore.shared
    @StateObject private var vaultAuth = VaultAuthManager.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootBrowserView(
                store: browser,
                tor: tor,
                bridgeStore: bridgeStore,
                settings: settings,
                vaultAuth: vaultAuth
            )
            .task {
                // Pre-compile lightweight tracker/ad blocker list once on launch
                _ = await ContentBlockerService.shared.loadRuleList()
                // Refresh RU bridges in background if older than 6 hours
                if settings.autoUpdateBridges {
                    let stale = bridgeStore.lastUpdatedAt.map { Date().timeIntervalSince($0) > 6 * 3600 } ?? true
                    if stale {
                        Task { await bridgeStore.updateFromNetwork() }
                    }
                }
                // Auto-start Tor if enabled
                if settings.autoConnectTor && tor.phase == .disconnected {
                    tor.connect()
                }
            }
            .onOpenURL { url in
                handleIncomingURL(url)
            }
            .onChange(of: scenePhase) { _, newPhase in
                vaultAuth.handleScenePhaseChange(
                    isActive: newPhase == .active,
                    isBackground: newPhase == .background
                )
            }
        }
    }

    private func handleIncomingURL(_ url: URL) {
        if url.scheme?.lowercased() == "darkonion" {
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let target = comps.queryItems?.first(where: { $0.name == "url" })?.value {
                browser.openInput(target, inNewTab: true)
            }
            return
        }
        browser.openInput(url.absoluteString, inNewTab: true)
    }
}
