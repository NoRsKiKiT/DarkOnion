import SwiftUI

struct RootBrowserView: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @ObservedObject var bridgeStore: BridgeStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var vaultAuth: VaultAuthManager

    @StateObject private var voiceService = VoiceSearchService()
    @State private var showVoiceSheet = false

    private var vaultTabList: [TabItem] {
        store.tabs.filter { $0.scope == .vault }
    }

    var body: some View {
        GeometryReader { geo in
            let metrics = DeviceMetrics(width: geo.size.width, height: geo.size.height)

            ZStack {
                WallpaperBackdrop(settings: settings)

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
                        findInPageBar.padding(.horizontal, 16).padding(.top, 8)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                // Compact Quick Comic/Vault Prev-Next Tab Pill when browsing inside porno scope!
                if store.activeScope == .vault && vaultAuth.isUnlocked && store.activeTab?.url != nil && vaultTabList.count > 1 && !store.showVideoHUD {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            HStack(spacing: 2) {
                                Button { store.switchTabByOffset(-1) } label: {
                                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold)).foregroundStyle(.white).frame(width: 32, height: 32)
                                }
                                Text("\(vaultTabList.count)")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.72))
                                Button { store.switchTabByOffset(1) } label: {
                                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.white).frame(width: 32, height: 32)
                                }
                            }
                            .padding(.horizontal, 6)
                            .background { LiquidGlassBackground(shape: Capsule(), tintOpacity: 0.72, interactive: true) }
                            .padding(.trailing, 18)
                            .padding(.bottom, metrics.bottomBarCapsuleHeight + 24)
                        }
                    }
                }

                // Floating Advanced Video HUD
                if store.showVideoHUD && store.activeTab?.url != nil {
                    VStack {
                        Spacer()
                        VideoHUDOverlay(store: store)
                            .padding(.bottom, metrics.bottomBarCapsuleHeight + 26)
                    }
                    .transition(.scale.combined(with: .opacity))
                    .zIndex(18)
                }

                // Floating Three-Piece Liquid Glass Bottom Bar
                VStack {
                    Spacer()
                    if let toast = store.toast {
                        ToastBanner(message: toast)
                            .padding(.bottom, 10)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if !store.videoLocked {
                        BottomLiquidBar(
                            metrics: metrics,
                            store: store,
                            tor: tor,
                            settings: settings,
                            onVoiceTap: { startVoiceInput() },
                            onOpenTorSheet: { store.showTorSheet = true }
                        )
                    }
                }

                if store.isEditingAddress {
                    AddressEditorOverlay(store: store, settings: settings, onVoiceTap: { startVoiceInput() })
                        .transition(.opacity)
                        .zIndex(20)
                }

                if showVoiceSheet {
                    voiceListeningOverlay.zIndex(25)
                }

                if vaultAuth.showPrivacyShield {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        VStack(spacing: 14) {
                            OnionShieldGlyph(statusColor: nil, size: 52)
                            Text(settings.effectiveDisguiseLabel)
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }
                    .transition(.opacity)
                    .zIndex(100)
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
        .sheet(isPresented: $store.showTorSheet) { TorControlSheet(tor: tor, bridgeStore: bridgeStore, settings: settings, browser: store) }
        .sheet(isPresented: $store.showBridgesSheet) { BridgesView(bridgeStore: bridgeStore, tor: tor, settings: settings) }
        .sheet(isPresented: $store.showTabsOverview) { TabsOverviewView(store: store, settings: settings, vaultAuth: vaultAuth) }
        .sheet(isPresented: $store.showTabSearch) { TabSearchOverlay(store: store, settings: settings, vaultAuth: vaultAuth) }
        .sheet(isPresented: $store.showSettings) { SettingsView(settings: settings, tor: tor, bridgeStore: bridgeStore, browser: store) }
        .sheet(isPresented: $store.showAddFavoriteSheet) { AddFavoriteSheet(store: store, settings: settings) }
        .sheet(isPresented: $store.showBookmarksSheet) { BookmarksManagerView(store: store, settings: settings) }
        .sheet(isPresented: $store.showPageMenu) { PageMenuSheet(store: store, tor: tor, settings: settings) }
        .sheet(isPresented: $store.showPerSiteSheet) {
            PerSiteSettingsSheet(host: store.activeTab?.url?.host ?? "", settings: settings, store: store)
        }
        .sheet(isPresented: $store.showSiteSecurity) { SiteSecuritySheet(store: store, tor: tor) }
        .sheet(isPresented: $store.showReaderMode) { ReaderModeView(title: store.readerTitle, blocks: store.readerBlocks) }
        .sheet(isPresented: $store.showOCRTranslator) { OCRTranslatorSheet(store: store, settings: settings) }
        .sheet(isPresented: $store.showOfflineArchive) { OfflineArchiveView(store: store, settings: settings) }
        .sheet(isPresented: $store.showQRScanner) {
            QRScannerSheet { scanned in
                if scanned.lowercased().hasPrefix("obfs4 ") || scanned.lowercased().hasPrefix("webtunnel ") || scanned.lowercased().hasPrefix("bridge ") {
                    let count = bridgeStore.addCustomBridges(text: scanned)
                    store.showToast(count > 0 ? "Добавлен мост Tor" : "Мост уже в списке", symbol: "point.3.connected.trianglepath.dotted", style: .success)
                } else { store.openInput(scanned) }
            }
        }
        .sheet(isPresented: $store.showDownloadsSheet) { DownloadsView(settings: settings) }
        .sheet(isPresented: $store.showHistorySheet) { HistoryView(store: store, settings: settings) }
        .alert(L10n.t("Открыть внешнее приложение?", "Open external app?"), isPresented: Binding(
            get: { store.pendingExternalURL != nil },
            set: { if !$0 { store.pendingExternalURL = nil } }
        )) {
            Button(L10n.t("Открыть", "Open")) {
                if let url = store.pendingExternalURL { UIApplication.shared.open(url) }
                store.pendingExternalURL = nil
            }
            Button(L10n.t("Отмена", "Cancel"), role: .cancel) { store.pendingExternalURL = nil }
        } message: { Text(store.pendingExternalURL?.absoluteString ?? "") }
    }

    private func torWaitingInterstitial(url: URL) -> some View {
        VStack(spacing: 18) {
            Spacer()
            OnionShieldGlyph(statusColor: tor.phase.isConnecting ? ThemePalette.warning : ThemePalette.danger, size: 54, isLight: ThemePalette.isLight, pulsing: tor.phase.isConnecting)
            VStack(spacing: 6) {
                Text(tor.phase.isConnecting ? L10n.t("Подключаем Tor…", "Connecting Tor…") : L10n.t("Ожидание сети Tor", "Waiting for Tor"))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                Text(url.host ?? url.absoluteString)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                    .lineLimit(1).padding(.horizontal, 36)
            }
            if case .connecting(let p, let summary) = tor.phase {
                VStack(spacing: 8) {
                    ProgressView(value: Double(p) / 100.0).tint(ThemePalette.online).frame(maxWidth: 220)
                    Text("\(p)% • \(summary)").font(.system(size: 12.5)).foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                }
            }
            HStack(spacing: 10) {
                Button { tor.connect() } label: {
                    Text(tor.phase.isConnecting ? L10n.t("Перезапуск", "Restart") : L10n.t("Подключить Tor", "Connect Tor"))
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(.black)
                        .padding(.horizontal, 20).padding(.vertical, 11).background(Capsule().fill(Color.white))
                }
                .buttonStyle(LiquidPressStyle())
                Button { store.showTorSheet = true } label: {
                    Text(L10n.t("Настроить", "Configure"))
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(ThemePalette.primaryText(highContrast: true))
                        .padding(.horizontal, 18).padding(.vertical, 11)
                        .background(Capsule().fill(ThemePalette.surface(mode: settings.themeMode)).overlay(Capsule().strokeBorder(ThemePalette.hairline(), lineWidth: 1)))
                }
                .buttonStyle(LiquidPressStyle())
            }
            Spacer()
        }
        .padding(.bottom, 70)
    }

    private var findInPageBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(ThemePalette.secondaryText(highContrast: true))
            TextField(L10n.t("Найти на странице…", "Find on page…"), text: $store.findQuery)
                .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .onSubmit { store.findCommand?(store.findQuery, true) }
            if !store.findStatusText.isEmpty {
                Text(store.findStatusText).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Button { store.findCommand?(store.findQuery, false) } label: { Image(systemName: "chevron.up").foregroundStyle(ThemePalette.primaryText(highContrast: true)) }
            Button { store.findCommand?(store.findQuery, true) } label: { Image(systemName: "chevron.down").foregroundStyle(ThemePalette.primaryText(highContrast: true)) }
            Button { store.clearFindCommand?(); withAnimation(Motion.snappy()) { store.showFindInPage = false } } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background { LiquidGlassBackground(shape: Capsule(), tintOpacity: 0.85, interactive: false) }
    }

    private func startVoiceInput() {
        showVoiceSheet = true; voiceService.transcript = ""
        voiceService.start { text in store.addressInput = text }
    }

    private var voiceListeningOverlay: some View {
        ZStack {
            Color.black.opacity(0.80).ignoresSafeArea().onTapGesture { voiceService.stop(); showVoiceSheet = false }
            VStack(spacing: 18) {
                Circle().fill(ThemePalette.online.opacity(0.18)).frame(width: 96, height: 96)
                    .overlay(Image(systemName: "mic.fill").font(.system(size: 38)).foregroundStyle(voiceService.isListening ? ThemePalette.online : .white))
                Text(voiceService.errorText ?? (voiceService.transcript.isEmpty ? L10n.t("Слушаю…", "Listening…") : voiceService.transcript))
                    .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white).multilineTextAlignment(.center).padding(.horizontal, 32)
                HStack(spacing: 12) {
                    Button(L10n.t("Отмена", "Cancel")) { voiceService.stop(); showVoiceSheet = false }
                        .foregroundStyle(.white.opacity(0.75)).padding(.horizontal, 18).padding(.vertical, 10).background(Capsule().fill(Color.white.opacity(0.12)))
                    Button(L10n.t("Найти", "Go")) {
                        let q = voiceService.transcript; voiceService.stop(); showVoiceSheet = false
                        if !q.isEmpty { store.openInput(q) }
                    }
                    .fontWeight(.semibold).foregroundStyle(.black).padding(.horizontal, 22).padding(.vertical, 10).background(Capsule().fill(Color.white))
                }
            }
        }
    }
}
