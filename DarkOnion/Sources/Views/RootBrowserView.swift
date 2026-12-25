import SwiftUI

struct RootBrowserView: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @ObservedObject var bridgeStore: BridgeStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var vaultAuth: VaultAuthManager
    @ObservedObject private var passwordManager = PasswordManagerService.shared

    @StateObject private var voiceService = VoiceSearchService()
    @State private var showVoiceSheet = false

    var body: some View {
        GeometryReader { geo in
            let metrics = DeviceMetrics(width: geo.size.width, height: geo.size.height)

            ZStack {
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

                // Floating Advanced Video HUD (auto-opens on play, auto-hides after 4s)
                if store.showVideoHUD && store.activeTab?.url != nil {
                    VStack {
                        Spacer()
                        VideoHUDOverlay(store: store, settings: settings)
                            .padding(.bottom, metrics.bottomBarCapsuleHeight + 22)
                    }
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                    .zIndex(18)
                }

                // Floating Three-Piece Liquid Glass Bottom Bar
                VStack {
                    Spacer()
                    if let pending = passwordManager.pendingSavePrompt {
                        passwordSaveBanner(pending)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if store.passwordFieldFocused && settings.offerSavePasswords && store.activeTab?.scope != .incognito && store.activeTab?.url != nil {
                        passwordAutofillPill
                            .padding(.bottom, 8)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                    }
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

                if !settings.hasCompletedOnboarding {
                    OnboardingView(settings: settings, tor: tor, browser: store)
                        .transition(.opacity)
                        .zIndex(80)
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { WallpaperBackdrop(settings: settings) }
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
        .sheet(isPresented: $store.showVideoDownloader) { VideoDownloaderSheet(store: store, tor: tor, settings: settings) }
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
        .sheet(isPresented: $store.showPasswordManager) { PasswordManagerView(settings: settings) }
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

    // MARK: - Chrome-style Password Save Prompt & Face ID Autofill Pill

    private func passwordSaveBanner(_ pending: PendingPasswordSave) -> some View {
        let isLight = settings.themeMode == .light
        let primary = ThemePalette.primaryText(highContrast: true)
        let secondary = ThemePalette.secondaryText(highContrast: true)
        return HStack(spacing: 10) {
            TelegramSquircleIcon(symbol: "key.fill", colors: [Color(hex: "0A84FF")], size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.t("Сохранить пароль?", "Save password?"))
                    .font(ThemePalette.uiFont(13.5, weight: .semibold))
                    .foregroundStyle(primary)
                Text(pending.username.isEmpty ? pending.domain : "\(pending.username) • \(pending.domain)")
                    .font(ThemePalette.uiFont(11.5))
                    .foregroundStyle(secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Button(L10n.t("Нет", "No")) {
                withAnimation(Motion.snappy(reduced: settings.reducedMotionOverride)) {
                    passwordManager.dismissPendingSave()
                }
            }
            .font(ThemePalette.uiFont(12.5, weight: .medium))
            .foregroundStyle(secondary)
            .buttonStyle(.plain)

            Button {
                Task {
                    let ok = await passwordManager.confirmPendingSave()
                    if ok {
                        store.showToast(L10n.t("Пароль сохранён (AES-256)", "Password saved (AES-256)"), symbol: "key.fill", style: .success)
                    }
                }
            } label: {
                Text(L10n.t("Сохранить", "Save"))
                    .font(ThemePalette.uiFont(12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color(hex: "0A84FF")))
            }
            .buttonStyle(LiquidPressStyle())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(ThemePalette.surface(mode: settings.themeMode))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.12), lineWidth: 0.7))
        )
        .shadow(color: .black.opacity(isLight ? 0.12 : 0.45), radius: 12, y: 6)
    }

    private var passwordAutofillPill: some View {
        let primary = ThemePalette.primaryText(highContrast: true)
        return Button {
            Haptics.light()
            Task {
                let host = store.activeTab?.url?.host
                let wasUnlocked = passwordManager.isUnlocked
                var unlocked = wasUnlocked
                if !unlocked {
                    unlocked = await passwordManager.unlock(reason: L10n.t("Заполнить пароль для \(host ?? "сайта")", "Fill password for \(host ?? "site")"))
                }
                guard unlocked else { return }
                let matches = passwordManager.matchingCredentials(for: host)
                if let first = matches.first, matches.count == 1 {
                    store.fillLoginCommand?(first.username, first.password)
                    store.passwordFieldFocused = false
                    if !wasUnlocked { passwordManager.lock() }
                    store.showToast(L10n.t("Пароль подставлен", "Password filled"), symbol: "key.fill", style: .success)
                } else {
                    store.showPasswordManager = true
                }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "key.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: "0A84FF"))
                Text(L10n.t("Заполнить пароль (Face ID)", "Autofill Password (Face ID)"))
                    .font(ThemePalette.uiFont(12.5, weight: .semibold))
                    .foregroundStyle(primary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
                LiquidGlassBackground(shape: Capsule(), tintOpacity: max(0.75, settings.glassOpacity), interactive: true)
            }
        }
        .buttonStyle(LiquidPressStyle())
    }
}
