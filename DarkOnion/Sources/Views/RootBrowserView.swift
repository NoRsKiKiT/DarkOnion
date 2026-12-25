import SwiftUI

struct RootBrowserView: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @ObservedObject var bridgeStore: BridgeStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var vaultAuth: VaultAuthManager

    @StateObject private var voiceService = VoiceSearchService()
    @State private var showVoiceSheet = false

    var body: some View {
        GeometryReader { geo in
            let metrics = DeviceMetrics(width: geo.size.width, height: geo.size.height)

            ZStack {
                // Wallpaper & Pure OLED #000000 layer
                WallpaperBackdrop(settings: settings)

                // Active Content: Start Page or WKWebView (with Fail-Closed Tor Guard)
                if let tab = store.activeTab, let url = tab.url {
                    if tor.shouldBlockClearnetRequests || (tab.isOnion && !tor.phase.isConnected && settings.torMode != .customSocks5) {
                        torWaitingInterstitial(url: url)
                    } else {
                        WebViewContainer(
                            tab: tab,
                            url: url,
                            proxyGeneration: tor.proxyGeneration,
                            store: store,
                            tor: tor,
                            settings: settings
                        )
                        .id("\(tab.id.uuidString)-\(tor.proxyGeneration.uuidString)")
                        .ignoresSafeArea(edges: .bottom)
                        .overlay {
                            if settings.comicBrightnessDimmer > 0.01 && !settings.forceDarkWebsites {
                                Color.black.opacity(settings.comicBrightnessDimmer)
                                    .allowsHitTesting(false)
                                    .ignoresSafeArea()
                            }
                        }
                    }
                } else {
                    StartPageView(
                        metrics: metrics,
                        store: store,
                        tor: tor,
                        settings: settings,
                        onOpenTorSheet: { store.showTorSheet = true }
                    )
                }

                // Floating Find-In-Page Bar
                if store.showFindInPage {
                    VStack {
                        findInPageBar
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                // Floating Three-Piece Liquid Glass Bottom Bar
                VStack {
                    Spacer()
                    if let toast = store.toast {
                        ToastBanner(message: toast)
                            .padding(.bottom, 10)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    BottomLiquidBar(
                        metrics: metrics,
                        store: store,
                        tor: tor,
                        settings: settings,
                        onVoiceTap: { startVoiceInput() },
                        onOpenTorSheet: { store.showTorSheet = true }
                    )
                }

                // Address Editor Overlay
                if store.isEditingAddress {
                    AddressEditorOverlay(
                        store: store,
                        settings: settings,
                        onVoiceTap: { startVoiceInput() }
                    )
                    .transition(.opacity)
                    .zIndex(20)
                }

                // Voice Listening Indicator Overlay
                if showVoiceSheet {
                    voiceListeningOverlay
                        .zIndex(25)
                }

                // App Switcher Privacy Blur Shield
                if vaultAuth.showPrivacyShield {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        VStack(spacing: 14) {
                            OnionShieldGlyph(statusColor: nil, size: 52)
                            Text("DarkOnion")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }
                    .transition(.opacity)
                    .zIndex(100)
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $store.showTorSheet) {
            TorControlSheet(tor: tor, bridgeStore: bridgeStore, settings: settings, browser: store)
        }
        .sheet(isPresented: $store.showBridgesSheet) {
            BridgesView(bridgeStore: bridgeStore, tor: tor, settings: settings)
        }
        .sheet(isPresented: $store.showTabsOverview) {
            TabsOverviewView(store: store, settings: settings, vaultAuth: vaultAuth)
        }
        .sheet(isPresented: $store.showSettings) {
            SettingsView(settings: settings, tor: tor, bridgeStore: bridgeStore, browser: store)
        }
        .sheet(isPresented: $store.showAddFavoriteSheet) {
            AddFavoriteSheet(store: store, settings: settings)
        }
        .sheet(isPresented: $store.showBookmarksSheet) {
            BookmarksManagerView(store: store, settings: settings)
        }
        .sheet(isPresented: $store.showPageMenu) {
            PageMenuSheet(store: store, tor: tor, settings: settings)
        }
        .sheet(isPresented: $store.showSiteSecurity) {
            SiteSecuritySheet(store: store, tor: tor)
        }
        .sheet(isPresented: $store.showReaderMode) {
            ReaderModeView(title: store.readerTitle, blocks: store.readerBlocks)
        }
        .sheet(isPresented: $store.showQRScanner) {
            QRScannerSheet { scanned in
                if scanned.lowercased().hasPrefix("obfs4 ") || scanned.lowercased().hasPrefix("webtunnel ") || scanned.lowercased().hasPrefix("bridge ") {
                    let count = bridgeStore.addCustomBridges(text: scanned)
                    store.showToast(count > 0 ? "Добавлен мост Tor" : "Мост уже в списке", symbol: "point.3.connected.trianglepath.dotted", style: .success)
                } else {
                    store.openInput(scanned)
                }
            }
        }
        .sheet(isPresented: $store.showDownloadsSheet) {
            DownloadsView(settings: settings)
        }
        .sheet(isPresented: $store.showHistorySheet) {
            HistoryView(store: store, settings: settings)
        }
        .alert("Открыть внешнее приложение?", isPresented: Binding(
            get: { store.pendingExternalURL != nil },
            set: { if !$0 { store.pendingExternalURL = nil } }
        )) {
            Button("Открыть") {
                if let url = store.pendingExternalURL {
                    UIApplication.shared.open(url)
                }
                store.pendingExternalURL = nil
            }
            Button("Отмена", role: .cancel) {
                store.pendingExternalURL = nil
            }
        } message: {
            Text(store.pendingExternalURL?.absoluteString ?? "")
        }
    }

    // MARK: - Fail-Closed Tor Interstitial

    private func torWaitingInterstitial(url: URL) -> some View {
        VStack(spacing: 18) {
            Spacer()
            OnionShieldGlyph(
                statusColor: tor.phase.isConnecting ? ThemePalette.warning : ThemePalette.danger,
                size: 54
            )
            VStack(spacing: 6) {
                Text(tor.phase.isConnecting ? "Подключаем Tor…" : "Ожидание сети Tor")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                Text(url.host ?? url.absoluteString)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                    .lineLimit(1)
                    .padding(.horizontal, 36)
            }
            if case .connecting(let p, let summary) = tor.phase {
                VStack(spacing: 8) {
                    ProgressView(value: Double(p) / 100.0)
                        .tint(ThemePalette.online)
                        .frame(maxWidth: 220)
                    Text("\(p)% • \(summary)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                }
            }
            HStack(spacing: 10) {
                Button {
                    tor.connect()
                } label: {
                    Text(tor.phase.isConnecting ? "Перезапуск" : "Подключить Tor")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .background(Capsule().fill(Color.white))
                }
                .buttonStyle(LiquidPressStyle())

                Button {
                    store.showTorSheet = true
                } label: {
                    Text("Настроить")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(Capsule().fill(ThemePalette.surface(pureOLED: true)).overlay(Capsule().strokeBorder(ThemePalette.hairline(), lineWidth: 1)))
                }
                .buttonStyle(LiquidPressStyle())
            }
            if !url.absoluteString.lowercased().contains(".onion") {
                Button("Открыть напрямую без Tor (отключить Kill-Switch)") {
                    settings.failClosedKillSwitch = false
                }
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.5))
                .padding(.top, 4)
            }
            Spacer()
        }
        .padding(.bottom, 70)
    }

    // MARK: - Find in Page Bar

    private var findInPageBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.6))
            TextField("Найти на странице…", text: $store.findQuery)
                .foregroundStyle(.white)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit {
                    store.findCommand?(store.findQuery, true)
                }
            if !store.findStatusText.isEmpty {
                Text(store.findStatusText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
            }
            Button { store.findCommand?(store.findQuery, false) } label: {
                Image(systemName: "chevron.up").foregroundStyle(.white)
            }
            Button { store.findCommand?(store.findQuery, true) } label: {
                Image(systemName: "chevron.down").foregroundStyle(.white)
            }
            Button {
                store.clearFindCommand?()
                withAnimation(Motion.snappy()) { store.showFindInPage = false }
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            LiquidGlassBackground(shape: Capsule(), tintOpacity: 0.85, interactive: false)
        }
    }

    // MARK: - Voice Overlay

    private func startVoiceInput() {
        showVoiceSheet = true
        voiceService.transcript = ""
        voiceService.start { text in
            store.addressInput = text
        }
    }

    private var voiceListeningOverlay: some View {
        ZStack {
            Color.black.opacity(0.80).ignoresSafeArea()
                .onTapGesture {
                    voiceService.stop()
                    showVoiceSheet = false
                }
            VStack(spacing: 18) {
                Circle()
                    .fill(ThemePalette.online.opacity(0.18))
                    .frame(width: 96, height: 96)
                    .overlay(
                        Image(systemName: "mic.fill")
                            .font(.system(size: 38))
                            .foregroundStyle(voiceService.isListening ? ThemePalette.online : .white)
                    )
                Text(voiceService.errorText ?? (voiceService.transcript.isEmpty ? "Слушаю…" : voiceService.transcript))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                HStack(spacing: 12) {
                    Button("Отмена") {
                        voiceService.stop()
                        showVoiceSheet = false
                    }
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.white.opacity(0.12)))

                    Button("Найти") {
                        let query = voiceService.transcript
                        voiceService.stop()
                        showVoiceSheet = false
                        if !query.isEmpty {
                            store.openInput(query)
                        }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.white))
                }
            }
        }
    }
}
