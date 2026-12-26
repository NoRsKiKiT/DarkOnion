import SwiftUI
import UIKit
import AVFoundation

// Shake-to-Panic notification bridge
extension Notification.Name {
    static let darkOnionDeviceDidShake = Notification.Name("darkOnionDeviceDidShake")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake {
            NotificationCenter.default.post(name: .darkOnionDeviceDidShake, object: nil)
        }
    }
}

@main
struct DarkOnionApp: App {
    @StateObject private var settings = AppSettings.shared
    @StateObject private var tor = TorManager.shared
    @StateObject private var bridgeStore = BridgeStore.shared
    @StateObject private var browser = BrowserStore.shared
    @StateObject private var vaultAuth = VaultAuthManager.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // Audio session best-effort for background Picture-in-Picture
        }
    }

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
                // Pre-compile both AdBlock Standard & Premium lists once on launch
                _ = await ContentBlockerService.shared.loadRuleList(mode: .standard)
                _ = await ContentBlockerService.shared.loadRuleList(mode: .premium)

                // Refresh RU bridges in background if stale
                if settings.autoUpdateBridges {
                    let stale = bridgeStore.lastUpdatedAt.map { Date().timeIntervalSince($0) > 6 * 3600 } ?? true
                    if stale {
                        Task { await bridgeStore.updateFromNetwork() }
                    }
                }
                if settings.hasCompletedOnboarding && settings.autoConnectTor && tor.phase == .disconnected {
                    tor.connect()
                }
            }
            .onOpenURL { url in
                handleIncomingURL(url)
            }
            .onReceive(NotificationCenter.default.publisher(for: .darkOnionDeviceDidShake)) { _ in
                if settings.panicShakeEnabled {
                    browser.triggerPanicAction()
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                vaultAuth.handleScenePhaseChange(
                    isActive: newPhase == .active,
                    isBackground: newPhase == .background
                )
                if newPhase == .inactive {
                    browser.autoEnterPiPIfPlayingCommand?()
                } else if newPhase == .active {
                    MotionParallaxManager.shared.setSuspended(false)
                    tor.refreshVPNStatus()
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 700_000_000)
                        tor.refreshVPNStatus()
                    }
                } else if newPhase == .background {
                    MotionParallaxManager.shared.setSuspended(true)
                    browser.autoEnterPiPIfPlayingCommand?()
                    browser.flushPendingSaves()
                    PasswordManagerService.shared.lock()
                    if settings.clearDataOnExit {
                        Task { await browser.wipeAllBrowsingData(includeVault: false) }
                    }
                }
            }
        }
    }

    private func handleIncomingURL(_ url: URL) {
        if url.scheme?.lowercased() == "darkonion" {
            switch url.host?.lowercased() {
            case "tor-connect":
                tor.connect()
                browser.showTorSheet = true
                return
            case "tor-new-circuit":
                tor.requestNewCircuit()
                browser.showToast(L10n.t("Новая цепочка Tor…", "New Tor circuit…"), symbol: "arrow.triangle.2.circlepath", style: .info)
                return
            case "tor-open":
                browser.showTorSheet = true
                return
            default:
                if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                   let target = comps.queryItems?.first(where: { $0.name == "url" })?.value {
                    browser.openInput(target, inNewTab: true)
                }
                return
            }
        }
        browser.openInput(url.absoluteString, inNewTab: true)
    }
}
