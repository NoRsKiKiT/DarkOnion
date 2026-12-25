import SwiftUI
import PhotosUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var tor: TorManager
    @ObservedObject var bridgeStore: BridgeStore
    @ObservedObject var browser: BrowserStore
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    @State private var showTorModal = false
    @State private var showBridgesModal = false
    @State private var showWipeConfirm = false
    @State private var showFullWipeConfirm = false
    @State private var selectedPhotoItem: PhotosPickerItem?

    private func matches(_ text: String) -> Bool {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return q.isEmpty || text.lowercased().contains(q)
    }

    private var rowBg: Color { ThemePalette.surface(mode: settings.themeMode) }
    private var bg: Color { ThemePalette.background(mode: settings.themeMode) }
    private var textPrimary: Color { ThemePalette.primaryText(highContrast: settings.highContrastText) }

    var body: some View {
        NavigationStack {
            List {
                if matches("tor onion мосты пинг vpn сеть прокси socks5 dynamic island") {
                    Section(L10n.t("СЕТЬ И ПОДКЛЮЧЕНИЕ", "NETWORK & CONNECTIVITY")) {
                        Button { showTorModal = true } label: {
                            settingsRow("shield.lefthalf.filled", [Color(hex: "9333EA"), Color(hex: "581C87")],
                                        L10n.t("Tor и сеть Onion", "Tor & Onion Network"), nil,
                                        tor.phase.isConnected ? "\(settings.torMode.shortLabel) • \(tor.currentLatencyMs) мс" : tor.phase.statusText)
                        }
                        .listRowBackground(rowBg)

                        Button { showBridgesModal = true } label: {
                            settingsRow("antenna.radiowaves.left.and.right", [Color(hex: "38BDF8"), Color(hex: "0284C7")],
                                        L10n.t("Мосты и тест пинга", "Bridges & Ping Test"), nil,
                                        "\(bridgeStore.bridges.count) шт.")
                        }
                        .listRowBackground(rowBg)

                        NavigationLink { vpnSettingsSubmenu } label: {
                            settingsRow("checkmark.shield.fill", [Color(hex: "34D399"), Color(hex: "059669")],
                                        L10n.t("Совместимость с VPN", "VPN Compatibility"), nil,
                                        tor.isExternalVPNActive ? L10n.t("Активен", "Active") : L10n.t("Ожидание", "Idle"), showChevron: false)
                        }
                        .listRowBackground(rowBg)
                    }
                }

                if matches("основные поиск язык русский english вкладки porno face id приватность реклама adblock cookie баннер") {
                    Section(L10n.t("БРАУЗЕР И ПРИВАТНОСТЬ", "BROWSER & PRIVACY")) {
                        NavigationLink { generalSettingsSubmenu } label: {
                            settingsRow("globe", [Color(hex: "3B82F6"), Color(hex: "1D4ED8")],
                                        L10n.t("Основные", "General"),
                                        L10n.t("Язык, поиск, жесты, видео HUD", "Language, search, gestures, video"),
                                        settings.language.title, showChevron: false)
                        }
                        .listRowBackground(rowBg)

                        NavigationLink { vaultSettingsSubmenu } label: {
                            settingsRow("faceid", [Color(hex: "FB923C"), Color(hex: "C2410C")],
                                        L10n.t("Папка \(settings.effectiveVaultName)", "Vault \(settings.effectiveVaultName)"), nil,
                                        settings.vaultFaceIDEnabled ? "Face ID" : L10n.t("Открыто", "Open"), showChevron: false)
                        }
                        .listRowBackground(rowBg)

                        NavigationLink { privacySettingsSubmenu } label: {
                            settingsRow("hand.raised.fill", [Color(hex: "F87171"), Color(hex: "B91C1C")],
                                        L10n.t("Приватность и AdBlock", "Privacy & AdBlock"),
                                        L10n.t("Реклама Premium, cookies, анти-редирект", "Premium adblock, cookies, redirects"),
                                        settings.adBlockMode.title, showChevron: false)
                        }
                        .listRowBackground(rowBg)
                    }
                }

                if matches("светлая темная oled черный тема обои фото стекло параллакс иконки маскировка калькулятор заметки паника") {
                    Section(L10n.t("ПЕРСОНАЛИЗАЦИЯ", "PERSONALIZATION")) {
                        NavigationLink { themeSubmenu } label: {
                            settingsRow("paintpalette.fill", [Color(hex: "C084FC"), Color(hex: "6366F1")],
                                        L10n.t("Тема: Светлая / Тёмная / OLED", "Theme: Light / Dark / OLED"), nil,
                                        settings.themeMode.title, showChevron: false)
                        }
                        .listRowBackground(rowBg)

                        NavigationLink { wallpaperSettingsSubmenu } label: {
                            settingsRow("photo.fill", [Color(hex: "2DD4BF"), Color(hex: "0F766E")],
                                        L10n.t("Обои, фото и стекло", "Wallpapers & Glass"), nil,
                                        settings.wallpaper.title, showChevron: false)
                        }
                        .listRowBackground(rowBg)

                        NavigationLink { appIconSettingsSubmenu } label: {
                            settingsRow("square.grid.2x2.fill", [Color(hex: "FBBF24"), Color(hex: "D97706")],
                                        L10n.t("Иконка, маскировка и жесты", "Icon, Disguise & Gestures"), nil,
                                        settings.selectedAppIcon.title, showChevron: false)
                        }
                        .listRowBackground(rowBg)
                    }
                }

                Section(L10n.t("ДАННЫЕ И ДИАГНОСТИКА", "DATA & DIAGNOSTICS")) {
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { browser.showOfflineArchive = true }
                    } label: {
                        settingsRow("tray.full.fill", [Color(hex: "6366F1"), Color(hex: "4338CA")],
                                    L10n.t("Оффлайн-архив", "Offline Archive"), nil,
                                    "\(OfflineArchiveManager.shared.items.count)")
                    }
                    .listRowBackground(rowBg)

                    NavigationLink { DiagnosticsView(tor: tor, bridgeStore: bridgeStore, settings: settings) } label: {
                        settingsRow("stethoscope", [Color(hex: "64748B"), Color(hex: "334155")],
                                    L10n.t("Диагностика DarkOnion", "Diagnostics"), nil, "v1.1", showChevron: false)
                    }
                    .listRowBackground(rowBg)
                }

                Section {
                    HStack {
                        Spacer()
                        Text("DarkOnion iOS v1.1 • Tor 0.4.9.18 + PT")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(bg.ignoresSafeArea())
            .searchable(text: $searchText, prompt: L10n.t("Поиск по настройкам", "Search settings"))
            .navigationTitle(L10n.t("Настройки", "Settings"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }.fontWeight(.semibold).foregroundStyle(textPrimary)
                }
            }
            .sheet(isPresented: $showTorModal) { TorControlSheet(tor: tor, bridgeStore: bridgeStore, settings: settings, browser: browser) }
            .sheet(isPresented: $showBridgesModal) { BridgesView(bridgeStore: bridgeStore, tor: tor, settings: settings) }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }

    private func settingsRow(_ symbol: String, _ colors: [Color], _ title: String, _ subtitle: String?, _ value: String?, showChevron: Bool = true) -> some View {
        HStack(spacing: 13) {
            TelegramSquircleIcon(symbol: symbol, colors: colors, size: 32)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title).font(.system(size: 15.5, weight: .medium)).foregroundStyle(textPrimary).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText)).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let value {
                Text(value).font(.system(size: 13.5)).foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText)).lineLimit(1)
            }
            if showChevron {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary.opacity(0.6))
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - Submenus

    private var vpnSettingsSubmenu: some View {
        Form {
            Section(L10n.t("Состояние и отказоустойчивость", "Status & Failover")) {
                HStack {
                    Text(L10n.t("Внешний VPN", "External VPN"))
                    Spacer()
                    Text(tor.isExternalVPNActive ? L10n.t("Обнаружен", "Detected") : L10n.t("Нет", "No"))
                        .foregroundStyle(tor.isExternalVPNActive ? ThemePalette.online : .secondary)
                }.listRowBackground(rowBg)
                HStack {
                    Text(L10n.t("Текущая сеть", "Network"))
                    Spacer()
                    Text(tor.currentNetworkKind.title).foregroundStyle(.secondary)
                }.listRowBackground(rowBg)
                Toggle(L10n.t("Автоподключение Tor при запуске", "Auto-connect Tor on launch"), isOn: $settings.autoConnectTor).listRowBackground(rowBg)
                Toggle(L10n.t("Авто-смена моста при обрыве (15с)", "Auto-failover bridge on stall"), isOn: $settings.autoFailoverBridges).listRowBackground(rowBg)
                Toggle(L10n.t("Live Activity / Dynamic Island", "Live Activity / Dynamic Island"), isOn: $settings.liveActivityEnabled).listRowBackground(rowBg)
                Toggle(L10n.t("Kill-Switch (строго через Tor)", "Kill-Switch (fail-closed)"), isOn: $settings.failClosedKillSwitch).listRowBackground(rowBg)
            }
            Section(L10n.t("Исключить страны выхода", "Exclude Exit Countries")) {
                TextField("RU, BY, CN", text: $settings.excludeCountries)
                    .autocorrectionDisabled().textInputAutocapitalization(.characters).listRowBackground(rowBg)
            }
        }
        .scrollContentBackground(.hidden).background(bg.ignoresSafeArea())
        .navigationTitle(L10n.t("VPN и Tor", "VPN & Tor"))
    }

    private var generalSettingsSubmenu: some View {
        Form {
            Section(L10n.t("Язык интерфейса", "Language")) {
                Picker(L10n.t("Язык", "Language"), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { lang in Text(lang.title).tag(lang) }
                }.pickerStyle(.segmented).listRowBackground(rowBg)
            }
            Section(L10n.t("Поиск по умолчанию", "Default Search")) {
                Picker(L10n.t("Поисковик", "Engine"), selection: $settings.defaultSearchEngine) {
                    ForEach(SearchEngine.allCases) { eng in Text("\(eng.title) \(eng.isOnion ? "(.onion)" : "")").tag(eng) }
                }.listRowBackground(rowBg)
            }
            Section(L10n.t("Поведение браузера", "Browser")) {
                Toggle(L10n.t("Видео плеер HUD (±10с, скорость, PiP)", "Video HUD (±10s, speed, PiP)"), isOn: $settings.videoHUDEnabled).listRowBackground(rowBg)
                Toggle(L10n.t("Скрывать панель при прокрутке", "Collapse bar on scroll"), isOn: $settings.autoHideBarOnScroll).listRowBackground(rowBg)
                Toggle(L10n.t("Свайп по капсуле меняет вкладки", "Swipe capsule to switch tabs"), isOn: $settings.swipeBarSwitchesTabs).listRowBackground(rowBg)
                Toggle(L10n.t("Тянуть вниз для обновления", "Pull to refresh"), isOn: $settings.pullToRefreshEnabled).listRowBackground(rowBg)
                Toggle(L10n.t("Версия для ПК по умолчанию", "Desktop mode by default"), isOn: $settings.defaultDesktopMode).listRowBackground(rowBg)
                Toggle(L10n.t("Восстанавливать вкладки", "Restore tabs"), isOn: $settings.restoreLastSession).listRowBackground(rowBg)
                Toggle(L10n.t("Карточка «Отчёт Tor» на главной", "Show Tor Report card"), isOn: $settings.showTorReportCard).listRowBackground(rowBg)
            }
            Section {
                Button(L10n.t("Вернуть 6 поисковиков Tor", "Restore 6 Tor engines")) { browser.resetDefaultFavorites() }.listRowBackground(rowBg)
            }
        }
        .scrollContentBackground(.hidden).background(bg.ignoresSafeArea())
        .navigationTitle(L10n.t("Основные", "General"))
    }

    private var vaultSettingsSubmenu: some View {
        Form {
            Section(L10n.t("Защита папки", "Vault Protection")) {
                TextField(L10n.t("Название", "Name"), text: $settings.vaultName).autocorrectionDisabled().textInputAutocapitalization(.never).listRowBackground(rowBg)
                Toggle(L10n.t("Защита Face ID / Код-пароль", "Face ID / Passcode"), isOn: $settings.vaultFaceIDEnabled).listRowBackground(rowBg)
                Picker(L10n.t("Автоблокировка", "Auto-lock"), selection: $settings.vaultAutoLockTimeout) {
                    ForEach(AutoLockTimeout.allCases) { t in Text(t.title).tag(t) }
                }.listRowBackground(rowBg)
                Toggle(L10n.t("Размывать экран в списке приложений", "Blur in App Switcher"), isOn: $settings.appSwitcherPrivacyBlur).listRowBackground(rowBg)
            }
            Section(L10n.t("Комиксы и видео", "Comics & Videos")) {
                Picker(L10n.t("Вид", "Layout"), selection: $settings.vaultViewStyle) {
                    ForEach(VaultViewStyle.allCases) { v in Text(v.title).tag(v) }
                }.listRowBackground(rowBg)
                Toggle(L10n.t("Сохранять авторизации и главы", "Persist logins & chapters"), isOn: $settings.vaultPersistCookies).listRowBackground(rowBg)
                Toggle(L10n.t("Размывать миниатюры", "Blur previews"), isOn: $settings.vaultBlurPreviews).listRowBackground(rowBg)
            }
            Section {
                Button(L10n.t("Очистить cookies папки", "Clear vault cookies"), role: .destructive) {
                    Task { await browser.wipeVaultCookiesOnly() }
                }.listRowBackground(rowBg)
            }
        }
        .scrollContentBackground(.hidden).background(bg.ignoresSafeArea())
        .navigationTitle(settings.effectiveVaultName)
    }

    private var privacySettingsSubmenu: some View {
        Form {
            Section("AdBlock Premium") {
                Picker(L10n.t("Блокировщик рекламы", "Ad Blocker"), selection: $settings.adBlockMode) {
                    ForEach(AdBlockMode.allCases) { m in Text(m.title).tag(m) }
                }.listRowBackground(rowBg)
                Text(settings.adBlockMode.description).font(.system(size: 12)).foregroundStyle(.secondary).listRowBackground(rowBg)
                Toggle(L10n.t("Анти-редирект (блокировать авто-вкладки)", "Anti-Redirect (block ad tabs)"), isOn: $settings.antiRedirectEnabled).listRowBackground(rowBg)
                HStack {
                    Text(L10n.t("Заблокировано редиректов", "Blocked redirects"))
                    Spacer()
                    Text("\(settings.totalBlockedRedirects)").foregroundStyle(ThemePalette.online).font(.system(size: 13.5, design: .monospaced))
                }.listRowBackground(rowBg)
            }
            Section(L10n.t("Cookie-баннеры (как в Safari)", "Cookie Banners (Safari-style)")) {
                Picker(L10n.t("Блокировка баннеров", "Cookie Banner Mode"), selection: $settings.cookieBannerMode) {
                    ForEach(CookieBannerMode.allCases) { c in Text(c.title).tag(c) }
                }.pickerStyle(.segmented).listRowBackground(rowBg)
            }
            Section(L10n.t("Защита страниц", "Page Protection")) {
                Picker(L10n.t("Уровень", "Level"), selection: $settings.securityLevel) {
                    ForEach(SecurityLevel.allCases) { lvl in Text(lvl.title).tag(lvl) }
                }.listRowBackground(rowBg)
                Toggle(L10n.t("Блокировать всплывающие окна", "Block popups"), isOn: $settings.blockPopups).listRowBackground(rowBg)
                Toggle(L10n.t("Спрашивать перед внешними app", "Confirm external apps"), isOn: $settings.confirmExternalApps).listRowBackground(rowBg)
                Toggle(L10n.t("Сохранять историю", "Save history"), isOn: $settings.saveHistory).listRowBackground(rowBg)
            }
            Section(L10n.t("Очистка", "Wipe")) {
                Button(L10n.t("Очистить кэш, cookies и историю", "Clear cache, cookies & history"), role: .destructive) { showWipeConfirm = true }.listRowBackground(rowBg)
                Button(L10n.t("Полный сброс (с папкой \(settings.effectiveVaultName))", "Full wipe (with vault)"), role: .destructive) { showFullWipeConfirm = true }.listRowBackground(rowBg)
            }
        }
        .scrollContentBackground(.hidden).background(bg.ignoresSafeArea())
        .navigationTitle(L10n.t("Приватность и AdBlock", "Privacy & AdBlock"))
        .confirmationDialog(L10n.t("Очистить cookies, кэш и историю?", "Clear cookies, cache & history?"), isPresented: $showWipeConfirm, titleVisibility: .visible) {
            Button(L10n.t("Очистить", "Clear"), role: .destructive) { Task { await browser.wipeAllBrowsingData(includeVault: false) } }
            Button(L10n.t("Отмена", "Cancel"), role: .cancel) {}
        }
        .confirmationDialog(L10n.t("Удалить ВСЕ данные?", "Delete ALL data?"), isPresented: $showFullWipeConfirm, titleVisibility: .visible) {
            Button(L10n.t("Удалить всё", "Delete all"), role: .destructive) { Task { await browser.wipeAllBrowsingData(includeVault: true) } }
            Button(L10n.t("Отмена", "Cancel"), role: .cancel) {}
        }
    }

    private var themeSubmenu: some View {
        Form {
            Section(L10n.t("Режим оформления", "Appearance Mode")) {
                Picker(L10n.t("Тема", "Theme"), selection: $settings.themeMode) {
                    ForEach(AppThemeMode.allCases) { m in
                        Label(m.title, systemImage: m.systemImage).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(rowBg)
                Toggle(L10n.t("Высококонтрастный текст", "High-contrast text"), isOn: $settings.highContrastText).listRowBackground(rowBg)
                Toggle(L10n.t("Тёмный OLED CSS на сайтах", "Force dark CSS on sites"), isOn: $settings.forceDarkWebsites).listRowBackground(rowBg)
                VStack(alignment: .leading) {
                    Text("\(L10n.t("Затемнение страниц", "Dimmer")): \(Int(settings.comicBrightnessDimmer * 100))%").font(.system(size: 13.5))
                    Slider(value: $settings.comicBrightnessDimmer, in: 0...0.6)
                }.listRowBackground(rowBg)
            }
            Section(L10n.t("Акцент", "Accent")) {
                ForEach(AppAccentPalette.allCases) { accent in
                    Button { Haptics.selection(); settings.accentPalette = accent } label: {
                        HStack {
                            Circle().fill(accent.color).frame(width: 22, height: 22)
                            Text(accent.title).foregroundStyle(textPrimary)
                            Spacer()
                            if settings.accentPalette == accent { Image(systemName: "checkmark").foregroundStyle(accent.color) }
                        }
                    }.listRowBackground(rowBg)
                }
            }
        }
        .scrollContentBackground(.hidden).background(bg.ignoresSafeArea())
        .navigationTitle(L10n.t("Тема", "Theme"))
    }

    private var wallpaperSettingsSubmenu: some View {
        ScrollView {
            VStack(spacing: 16) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    HStack(spacing: 12) {
                        TelegramSquircleIcon(symbol: "photo.on.rectangle.angled", colors: [Color(hex: "3B82F6"), Color(hex: "1D4ED8")], size: 32)
                        Text(L10n.t("Выбрать свои обои из Фото", "Pick custom wallpaper from Photos"))
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 16).fill(rowBg))
                }
                .onChange(of: selectedPhotoItem) { _, item in
                    guard let item else { return }
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                            let dest = docs.appendingPathComponent("custom_wallpaper.jpg")
                            try? data.write(to: dest)
                            await MainActor.run {
                                settings.customWallpaperPath = dest.path
                                settings.wallpaper = .customPhoto
                                Haptics.success()
                            }
                        }
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                    ForEach(WallpaperOption.allCases.filter { $0 != .customPhoto }) { wp in
                        let active = settings.wallpaper == wp
                        Button { Haptics.selection(); settings.wallpaper = wp } label: {
                            VStack(spacing: 8) {
                                ZStack(alignment: .topTrailing) {
                                    Group {
                                        if wp == .pureBlack { ThemePalette.background(mode: settings.themeMode) }
                                        else { Image(wp.rawValue).resizable().scaledToFill() }
                                    }
                                    .frame(height: 160).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(active ? Color.white : ThemePalette.hairline(), lineWidth: active ? 2.2 : 0.8))
                                    if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, .black).padding(8) }
                                }
                                Text(wp.title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(textPrimary)
                                Text(wp.subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }.buttonStyle(LiquidPressStyle())
                    }
                }

                VStack(spacing: 14) {
                    Toggle(L10n.t("Параллакс от гироскопа", "Gyroscope parallax"), isOn: $settings.gyroParallaxEnabled).foregroundStyle(textPrimary)
                    VStack(alignment: .leading) {
                        Text("\(L10n.t("Яркость обоев", "Wallpaper opacity")): \(Int(settings.wallpaperOpacity * 100))%").font(.system(size: 13.5)).foregroundStyle(textPrimary)
                        Slider(value: $settings.wallpaperOpacity, in: 0.25...1.0)
                    }
                    VStack(alignment: .leading) {
                        Text("\(L10n.t("Плотность стекла", "Glass tint")): \(Int(settings.glassOpacity * 100))%").font(.system(size: 13.5)).foregroundStyle(textPrimary)
                        Slider(value: $settings.glassOpacity, in: 0.25...0.92)
                    }
                }
                .padding(16).background(RoundedRectangle(cornerRadius: 16).fill(rowBg))
            }
            .padding(16)
        }
        .background(bg.ignoresSafeArea())
        .navigationTitle(L10n.t("Обои и стекло", "Wallpapers & Glass"))
    }

    private var appIconSettingsSubmenu: some View {
        Form {
            Section(L10n.t("Иконки (включая маскировку)", "Icons & Disguise")) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    ForEach(AlternateIconChoice.allCases) { choice in
                        let active = settings.selectedAppIcon == choice
                        Button { Haptics.selection(); settings.applyAlternateIcon(choice) } label: {
                            VStack(spacing: 6) {
                                Image(choice.previewAsset).resizable().scaledToFill()
                                    .frame(width: 62, height: 62).clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(active ? Color.white : ThemePalette.hairline(), lineWidth: active ? 2 : 0.7))
                                Text(choice.title).font(.system(size: 11.5, weight: active ? .bold : .medium)).foregroundStyle(textPrimary).lineLimit(1)
                            }
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6).listRowBackground(rowBg)
                TextField(L10n.t("Заголовок маскировки", "Disguise title"), text: $settings.disguiseLabel).listRowBackground(rowBg)
            }
            Section(L10n.t("Жест паники и отклик", "Panic Shake & Motion")) {
                Toggle(L10n.t("Встряхнуть iPhone → паника", "Shake iPhone → panic"), isOn: $settings.panicShakeEnabled).listRowBackground(rowBg)
                Toggle(L10n.t("Двойной тап по шапке → паника", "Double-tap header → panic"), isOn: $settings.doubleTapPanicAction).listRowBackground(rowBg)
                Toggle(L10n.t("Тактильный отклик (Haptics)", "Haptics"), isOn: $settings.hapticsEnabled).listRowBackground(rowBg)
                Toggle(L10n.t("Ускоренные анимации", "Reduced motion"), isOn: $settings.reducedMotionOverride).listRowBackground(rowBg)
            }
        }
        .scrollContentBackground(.hidden).background(bg.ignoresSafeArea())
        .navigationTitle(L10n.t("Иконка и маскировка", "Icons & Disguise"))
    }
}

private struct DiagnosticsView: View {
    @ObservedObject var tor: TorManager
    @ObservedObject var bridgeStore: BridgeStore
    @ObservedObject var settings: AppSettings

    var body: some View {
        List {
            Section(L10n.t("Компоненты", "Components")) {
                infoRow("DarkOnion", "v1.1.0 (build 2)")
                infoRow("Tor", "0.4.9.18 (CTor)")
                infoRow("Transports", "Lyrebird 0.10.1 / Snowflake 2.15.4")
                infoRow(L10n.t("Сеть", "Network"), tor.currentNetworkKind.title)
                infoRow("AdBlock", settings.adBlockMode.title)
                infoRow(L10n.t("Редиректов блок.", "Redirects blocked"), "\(settings.totalBlockedRedirects)")
                infoRow(L10n.t("Мостов в базе", "Bridges"), "\(bridgeStore.bridges.count)")
                infoRow(L10n.t("Экран", "Screen"), "\(Int(UIScreen.main.bounds.width))×\(Int(UIScreen.main.bounds.height)) pt")
            }
        }
        .listStyle(.insetGrouped).scrollContentBackground(.hidden)
        .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
        .navigationTitle(L10n.t("Диагностика", "Diagnostics"))
    }

    private func infoRow(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(ThemePalette.primaryText(highContrast: true))
            Spacer()
            Text(v).foregroundStyle(.secondary).font(.system(size: 13.5, design: .monospaced))
        }.listRowBackground(ThemePalette.surface(mode: settings.themeMode))
    }
}
