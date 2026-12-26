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
                    BottomLiquidBar(
                        metrics: metrics,
                        store: store,
                        tor: tor,
                        settings: settings,
                        onVoiceTap: { startVoiceInput() },
                        onOpenTorSheet: { store.showTorSheet = true }
                    )
                }

                // Optional comic reader edge tap zones (smooth page-down / page-up)
                if settings.comicTapTurnPages && store.activeTab?.url != nil && !store.isEditingAddress && !store.showShieldMenu {
                    HStack(spacing: 0) {
                        Color.clear
                            .frame(width: 54)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                Haptics.light()
                                NotificationCenter.default.post(name: .darkOnionComicScroll, object: -1)
                            }
                        Spacer()
                        Color.clear
                            .frame(width: 54)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                Haptics.light()
                                NotificationCenter.default.post(name: .darkOnionComicScroll, object: 1)
                            }
                    }
                    .padding(.top, 60)
                    .padding(.bottom, metrics.bottomBarCapsuleHeight + 28)
                }

                // Floating iOS Liquid Glass Shield Menu (photo-3.jpg style)
                if store.showShieldMenu {
                    ZStack(alignment: .bottomLeading) {
                        Color.black.opacity(settings.themeMode == .light ? 0.14 : 0.34)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                    store.showShieldMenu = false
                                }
                            }
                        shieldGlassPopoverMenu(metrics: metrics)
                            .padding(.leading, metrics.horizontalPadding + (metrics.isCompact ? 42 : 48))
                            .padding(.bottom, metrics.bottomBarCapsuleHeight + metrics.bottomBarPaddingBottom + 18)
                            .transition(.scale(scale: 0.86, anchor: .bottomLeading).combined(with: .opacity))
                    }
                    .zIndex(22)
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

    // MARK: - True iOS Liquid Glass Floating Shield Menu (photo-2 upgraded)

    private func shieldGlassPopoverMenu(metrics: DeviceMetrics) -> some View {
        let isLight = settings.themeMode == .light
        let fg: Color = isLight ? Color(hex: "1C1C1E") : .white
        let subFg: Color = isLight ? Color.black.opacity(0.45) : Color.white.opacity(0.55)
        let divColor: Color = isLight ? Color.black.opacity(0.09) : Color.white.opacity(0.14)
        let hasWebPage = store.activeTab?.url != nil
        let statusColor: Color = tor.phase.isConnected ? ThemePalette.online : (tor.phase.isConnecting ? ThemePalette.warning : (tor.phase.isErrorColor ? ThemePalette.danger : subFg))
        let maxMenuH = max(320, metrics.height - metrics.bottomBarCapsuleHeight - metrics.bottomBarPaddingBottom - 96)
        let menuShape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                // Section 1: Tor Network
                shieldMenuRow(
                    symbol: "power",
                    title: tor.phase.isConnected
                        ? L10n.t("Выключить Tor", "Disconnect Tor")
                        : (tor.phase.isConnecting ? L10n.t("Остановить Tor…", "Cancel Tor…") : L10n.t("Включить Tor", "Connect Tor")),
                    trailingDot: statusColor,
                    fg: fg
                ) {
                    closeShieldMenu()
                    tor.toggleConnection()
                }
                shieldMenuRow(
                    symbol: "shield.lefthalf.filled",
                    title: L10n.t("Tor и мосты…", "Tor & Bridges…"),
                    fg: fg
                ) {
                    closeShieldMenu()
                    store.showTorSheet = true
                }
                if tor.phase.isConnected {
                    shieldMenuRow(
                        symbol: "arrow.triangle.2.circlepath",
                        title: L10n.t("Новая цепочка (IP)", "New Circuit (IP)"),
                        fg: fg
                    ) {
                        closeShieldMenu()
                        tor.requestNewCircuit()
                    }
                }

                // Section 2: Page Tools (Translate + Photos + Offline Save + Find + Reader)
                if hasWebPage {
                    Divider().background(divColor).padding(.horizontal, 14).padding(.vertical, 3)

                    shieldMenuRow(
                        symbol: "translate",
                        title: store.isPageTranslated
                            ? L10n.t("Показать оригинал", "Show Original")
                            : L10n.t("Перевести сайт и фото", "Translate Site & Photos"),
                        trailingDot: store.isPageTranslated ? ThemePalette.online : nil,
                        fg: fg
                    ) {
                        closeShieldMenu()
                        let lang = settings.language == .en ? "en" : "ru"
                        store.translatePageCommand?(lang)
                    }
                    shieldMenuRow(
                        symbol: "text.viewfinder",
                        title: L10n.t("Перевести текст на фото", "Translate Photo Text"),
                        fg: fg
                    ) {
                        closeShieldMenu()
                        store.extractImagesForOCRCommand? { urls in
                            guard let first = urls.first else {
                                Task { @MainActor in
                                    store.showToast(L10n.t("Картинки не найдены", "No images found"), symbol: "photo", style: .info)
                                }
                                return
                            }
                            Task {
                                if let data = await ImageOCRService.downloadImageData(from: first, usingTor: tor.phase.isConnected),
                                   let img = UIImage(data: data) {
                                    let blocks = await ImageOCRService.recognizeBlocks(from: img)
                                    await MainActor.run {
                                        store.ocrImage = img
                                        store.ocrBlocks = blocks
                                        store.ocrExtractedText = blocks.map(\.text).joined(separator: "\n")
                                        store.showOCRTranslator = true
                                    }
                                } else {
                                    await MainActor.run {
                                        store.showToast(L10n.t("Не удалось загрузить фото", "Failed to load image"), symbol: "exclamationmark.triangle", style: .warning)
                                    }
                                }
                            }
                        }
                    }
                    shieldMenuRow(
                        symbol: store.isCurrentPageInReadingList ? "bookmark.fill" : "bookmark",
                        title: store.isCurrentPageInReadingList
                            ? L10n.t("Убрать из «Дочитать»", "Remove from Read Later")
                            : L10n.t("Дочитать позже", "Read Later"),
                        trailingDot: store.isCurrentPageInReadingList ? settings.accentPalette.color : nil,
                        fg: fg
                    ) {
                        closeShieldMenu()
                        store.toggleCurrentPageInReadingList()
                    }
                    shieldMenuRow(
                        symbol: "arrow.down.doc",
                        title: L10n.t("Скачать сайт оффлайн", "Save Site Offline"),
                        fg: fg
                    ) {
                        closeShieldMenu()
                        store.saveOfflineArchiveCommand?()
                    }
                    shieldMenuRow(
                        symbol: "magnifyingglass",
                        title: L10n.t("Найти на странице", "Find on Page"),
                        fg: fg
                    ) {
                        closeShieldMenu()
                        withAnimation(Motion.snappy()) { store.showFindInPage = true }
                    }
                    shieldMenuRow(
                        symbol: "doc.plaintext",
                        title: L10n.t("Режим чтения", "Reader Mode"),
                        fg: fg
                    ) {
                        closeShieldMenu()
                        store.extractReaderCommand? { title, blocks in
                            Task { @MainActor in
                                store.readerTitle = title
                                store.readerBlocks = blocks
                                store.showReaderMode = true
                            }
                        }
                    }
                }

                // Section 3: Compact Live Toggles
                Divider().background(divColor).padding(.horizontal, 14).padding(.vertical, 3)

                shieldMenuRow(
                    symbol: settings.adBlockMode == .off ? "hand.raised.slash" : "hand.raised.fill",
                    title: "AdBlock Premium",
                    trailingToggleOn: settings.adBlockMode != .off,
                    fg: fg
                ) {
                    settings.adBlockMode = (settings.adBlockMode == .off) ? .premium : .off
                    closeShieldMenu()
                    store.reloadCommand?()
                    store.showToast(
                        settings.adBlockMode == .off ? L10n.t("AdBlock выключен", "AdBlock off") : L10n.t("AdBlock включён", "AdBlock on"),
                        symbol: "hand.raised.fill", style: .info
                    )
                }
                shieldMenuRow(
                    symbol: settings.cookieBannerMode == .off ? "eye" : "eye.slash",
                    title: L10n.t("Скрытие cookie-окон", "Hide Cookie Popups"),
                    trailingToggleOn: settings.cookieBannerMode != .off,
                    fg: fg
                ) {
                    settings.cookieBannerMode = (settings.cookieBannerMode == .off) ? .strict : .off
                    closeShieldMenu()
                    store.reloadCommand?()
                }
                shieldMenuRow(
                    symbol: settings.comicStripMode ? "rectangle.split.1x2.fill" : "rectangle.split.1x2",
                    title: L10n.t("Лента комиксов", "Comic Strip Mode"),
                    trailingToggleOn: settings.comicStripMode,
                    fg: fg
                ) {
                    settings.comicStripMode.toggle()
                    store.applyComicStripCommand?(settings.comicStripMode)
                    closeShieldMenu()
                }
                shieldMenuRow(
                    symbol: settings.forceDarkWebsites ? "moon.fill" : "moon",
                    title: L10n.t("Тёмный OLED CSS", "Force Dark OLED"),
                    trailingToggleOn: settings.forceDarkWebsites,
                    fg: fg
                ) {
                    settings.forceDarkWebsites.toggle()
                    store.toggleDarkCSSCommand?(settings.forceDarkWebsites)
                    closeShieldMenu()
                }

                // Section 4: Settings & Security
                Divider().background(divColor).padding(.horizontal, 14).padding(.vertical, 3)

                if hasWebPage {
                    shieldMenuRow(
                        symbol: "slider.horizontal.3",
                        title: L10n.t("Настройки сайта…", "Website Settings…"),
                        fg: fg
                    ) {
                        closeShieldMenu()
                        store.showPerSiteSheet = true
                    }
                    shieldMenuRow(
                        symbol: "lock.shield",
                        title: L10n.t("Безопасность сайта…", "Site Security…"),
                        fg: fg
                    ) {
                        closeShieldMenu()
                        store.showSiteSecurity = true
                    }
                }
                shieldMenuRow(
                    symbol: "gearshape",
                    title: L10n.t("Все настройки…", "All Settings…"),
                    fg: fg
                ) {
                    closeShieldMenu()
                    store.showSettings = true
                }
            }
            .padding(.vertical, 8)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: min(290, metrics.width - 44))
        .frame(maxHeight: maxMenuH)
        .background {
            LiquidGlassBackground(
                shape: menuShape,
                tintOpacity: max(0.32, settings.glassOpacity * 0.62),
                interactive: false,
                specularStrength: 1.15
            )
            .overlay {
                menuShape.fill(
                    LinearGradient(
                        colors: isLight
                            ? [Color.white.opacity(0.30), Color.white.opacity(0.06), Color.white.opacity(0.18)]
                            : [Color.white.opacity(0.14), Color.white.opacity(0.02), Color.white.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
            .clipShape(menuShape)
        }
        .shadow(color: .black.opacity(isLight ? 0.18 : 0.55), radius: 28, y: 12)
    }

    private func shieldMenuRow(
        symbol: String,
        title: String,
        trailingDot: Color? = nil,
        trailingToggleOn: Bool? = nil,
        fg: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.light()
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 15.5, weight: .regular))
                    .foregroundStyle(fg.opacity(0.92))
                    .frame(width: 22, alignment: .center)
                Text(title)
                    .font(ThemePalette.uiFont(14.5, weight: .regular))
                    .foregroundStyle(fg)
                    .lineLimit(1)
                    .minimumScaleFactor(0.86)
                Spacer(minLength: 6)
                if let trailingToggleOn {
                    Image(systemName: trailingToggleOn ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(trailingToggleOn ? ThemePalette.online : fg.opacity(0.28))
                } else if let trailingDot {
                    Circle()
                        .fill(trailingDot)
                        .frame(width: 8, height: 8)
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 8.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func closeShieldMenu() {
        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.22)) {
            store.showShieldMenu = false
        }
    }
}

private extension TorConnectionPhase {
    var isErrorColor: Bool {
        if case .error = self { return true }
        return false
    }
}

extension Notification.Name {
    static let darkOnionComicScroll = Notification.Name("darkOnionComicScroll")
}
