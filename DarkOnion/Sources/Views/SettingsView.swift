import SwiftUI
import PhotosUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var tor: TorManager
    @ObservedObject var bridgeStore: BridgeStore
    @ObservedObject var browser: BrowserStore
    @Environment(\.dismiss) private var dismiss

    @State private var showTorModal = false
    @State private var showBridgesModal = false
    @State private var showUpdatesSheet = false
    @State private var showDiagnosticsSheet = false
    @State private var showWipeConfirm = false
    @State private var showFullWipeConfirm = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @ObservedObject private var updateChecker = UpdateCheckerService.shared
    @ObservedObject private var archive = OfflineArchiveManager.shared

    private var rowBg: Color { ThemePalette.surface(mode: settings.themeMode) }
    private var bg: Color { ThemePalette.background(mode: settings.themeMode) }
    private var textPrimary: Color { ThemePalette.primaryText(highContrast: settings.highContrastText) }
    private var textSecondary: Color { ThemePalette.secondaryText(highContrast: settings.highContrastText) }
    private var isLight: Bool { settings.themeMode == .light }

    private var torStatusBadgeText: String {
        if tor.phase.isConnected {
            return tor.currentLatencyMs > 0 ? L10n.t("\(tor.currentLatencyMs) мс", "\(tor.currentLatencyMs) ms") : L10n.t("Вкл", "On")
        }
        if case .connecting(let p, _) = tor.phase { return "\(p)%" }
        if tor.isExternalVPNActive { return "VPN" }
        return L10n.t("Выкл", "Off")
    }

    private var torStatusDotColor: Color {
        switch tor.phase {
        case .connected: return ThemePalette.online
        case .connecting: return ThemePalette.warning
        case .error: return ThemePalette.danger
        case .disconnected: return tor.isExternalVPNActive ? Color(hex: "0A84FF") : textSecondary.opacity(0.45)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                // Safari-style clean brand banner row
                Section {
                    HStack(spacing: 14) {
                        Image(settings.selectedAppIcon.previewAsset)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 52, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 12.5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                                    .strokeBorder(isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.16), lineWidth: 0.7)
                            )
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(settings.effectiveDisguiseLabel)
                                .font(ThemePalette.uiFont(19, weight: .semibold))
                                .foregroundStyle(textPrimary)
                            Text(L10n.t("Приватный браузер • WebKit + Tor", "Private browser • WebKit + Tor"))
                                .font(ThemePalette.uiFont(12.5))
                                .foregroundStyle(textSecondary)
                        }
                        Spacer()
                        Text("V 1.0")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(isLight ? Color.black.opacity(0.05) : Color.white.opacity(0.08)))
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(rowBg)
                }

                // 1. SEARCH & TRANSLATION (top priority like Safari)
                Section {
                    HStack(spacing: 12) {
                        safariIcon("magnifyingglass", Color(hex: "0A84FF"))
                        Picker(L10n.t("Поисковая система", "Search Engine"), selection: $settings.defaultSearchEngine) {
                            ForEach(SearchEngine.selectableSearchEngines) { eng in
                                Text(eng.isOnion ? "\(eng.title) (.onion)" : eng.title).tag(eng)
                            }
                        }
                        .tint(textSecondary)
                    }
                    .listRowBackground(rowBg)

                    HStack(spacing: 12) {
                        safariIcon("translate", Color(hex: "5856D6"))
                        Picker(L10n.t("Язык перевода", "Translation Language"), selection: $settings.translationTarget) {
                            ForEach(TranslationLanguage.allCases) { lang in
                                Text(lang.title).tag(lang)
                            }
                        }
                        .tint(textSecondary)
                    }
                    .listRowBackground(rowBg)
                } header: {
                    Text(L10n.t("ПОИСК И ПЕРЕВОД", "SEARCH & TRANSLATION"))
                } footer: {
                    Text(L10n.t("Перевод сайтов и комиксов запускается через значок щита в нижней панели.", "Page and comic translation is launched from the shield icon in the bottom bar."))
                }

                // 2. TOR & NETWORK
                Section {
                    Button {
                        Haptics.light()
                        showTorModal = true
                    } label: {
                        HStack(spacing: 12) {
                            safariIcon("shield.lefthalf.filled", Color(hex: "7C5CFF"))
                            Text(L10n.t("Tor и сеть", "Tor & Network"))
                                .font(ThemePalette.uiFont(15.5))
                                .foregroundStyle(textPrimary)
                            Spacer()
                            HStack(spacing: 6) {
                                Circle().fill(torStatusDotColor).frame(width: 7.5, height: 7.5)
                                Text(torStatusBadgeText)
                                    .font(ThemePalette.uiFont(14))
                                    .foregroundStyle(textSecondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary.opacity(0.5))
                        }
                    }
                    .listRowBackground(rowBg)

                    Button {
                        Haptics.light()
                        showBridgesModal = true
                    } label: {
                        safariNavRow("antenna.radiowaves.left.and.right", Color(hex: "0EA5A4"),
                                     L10n.t("Мосты и пинг", "Bridges & Ping"),
                                     "\(bridgeStore.bridges.filter(\.isSelected).count) / \(bridgeStore.bridges.count)")
                    }
                    .listRowBackground(rowBg)

                    HStack(spacing: 12) {
                        safariIcon("bolt.fill", Color(hex: "30B866"))
                        Toggle(L10n.t("Подключать Tor при запуске", "Connect Tor on launch"), isOn: $settings.autoConnectTor)
                            .font(ThemePalette.uiFont(15.5))
                            .tint(Color(hex: "30B866"))
                    }
                    .listRowBackground(rowBg)
                } header: {
                    Text(L10n.t("СЕТЬ И TOR", "NETWORK & TOR"))
                } footer: {
                    Text(tor.isExternalVPNActive
                         ? L10n.t("Обнаружен активный VPN — режим «Авто» подберёт оптимальный маршрут.", "External VPN detected — Auto mode picks the fastest route.")
                         : L10n.t("Если провайдер ограничивает Tor, выберите «Мосты» или «Snowflake» внутри «Tor и сеть».", "If Tor is throttled, pick Bridges or Snowflake inside Tor & Network."))
                }

                // 3. GENERAL (Safari core)
                Section {
                    NavigationLink { generalSettingsSubmenu } label: {
                        compactRow("safari.fill", Color(hex: "0A84FF"),
                                   L10n.t("Основные", "General"),
                                   settings.language.title, showChevron: false)
                    }
                    .listRowBackground(rowBg)

                    HStack(spacing: 12) {
                        safariIcon("arrow.up.and.down", Color(hex: "636366"))
                        Toggle(L10n.t("Скрывать панель при прокрутке", "Compact bar on scroll"), isOn: $settings.autoHideBarOnScroll)
                            .font(ThemePalette.uiFont(15.5))
                    }
                    .listRowBackground(rowBg)

                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { browser.showDownloadsSheet = true }
                    } label: {
                        safariNavRow("arrow.down.circle.fill", Color(hex: "0A84FF"),
                                     L10n.t("Загрузки", "Downloads"), nil)
                    }
                    .listRowBackground(rowBg)

                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { browser.showHistorySheet = true }
                    } label: {
                        safariNavRow("clock.arrow.circlepath", Color(hex: "8E8E93"),
                                     L10n.t("История", "History"), nil)
                    }
                    .listRowBackground(rowBg)

                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { browser.showOfflineArchive = true }
                    } label: {
                        safariNavRow("tray.full.fill", Color(hex: "14B8A6"),
                                     L10n.t("Оффлайн-архив", "Offline Archive"),
                                     "\(archive.items.count)")
                    }
                    .listRowBackground(rowBg)
                } header: {
                    Text(L10n.t("ОБЩИЕ", "GENERAL"))
                }

                // 4. PRIVACY & SECURITY (Safari-style inline quick toggles)
                Section {
                    NavigationLink { privacySettingsSubmenu } label: {
                        compactRow("hand.raised.fill", Color(hex: "E5484D"),
                                   L10n.t("Приватность и AdBlock", "Privacy & AdBlock"),
                                   settings.adBlockMode.title, showChevron: false)
                    }
                    .listRowBackground(rowBg)

                    HStack(spacing: 12) {
                        safariIcon("network.badge.shield.half.filled", Color(hex: "F97316"))
                        Toggle(L10n.t("Блокировка WebRTC", "Block WebRTC"), isOn: $settings.blockWebRTC)
                            .font(ThemePalette.uiFont(15.5))
                    }
                    .listRowBackground(rowBg)

                    HStack(spacing: 12) {
                        safariIcon("lock.fill", Color(hex: "30B866"))
                        Toggle(L10n.t("HTTPS-Only (кроме .onion)", "HTTPS-Only (except .onion)"), isOn: $settings.httpsOnlyClearnet)
                            .font(ThemePalette.uiFont(15.5))
                    }
                    .listRowBackground(rowBg)

                    HStack(spacing: 12) {
                        safariIcon("trash.fill", Color(hex: "EF4444"))
                        Toggle(L10n.t("Очищать данные при выходе", "Clear data on exit"), isOn: $settings.clearDataOnExit)
                            .font(ThemePalette.uiFont(15.5))
                    }
                    .listRowBackground(rowBg)

                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { browser.showPasswordManager = true }
                    } label: {
                        safariNavRow("key.fill", Color(hex: "636366"),
                                     L10n.t("Пароли", "Passwords"), "Face ID")
                    }
                    .listRowBackground(rowBg)

                    NavigationLink { vaultSettingsSubmenu } label: {
                        compactRow("faceid", Color(hex: "FF9500"),
                                   settings.neutralVaultLabel,
                                   settings.vaultFaceIDEnabled ? "Face ID" : L10n.t("Открыто", "Open"), showChevron: false)
                    }
                    .listRowBackground(rowBg)
                } header: {
                    Text(L10n.t("КОНФИДЕНЦИАЛЬНОСТЬ И БЕЗОПАСНОСТЬ", "PRIVACY & SECURITY"))
                } footer: {
                    Text(L10n.t("Блокировка WebRTC предотвращает утечку реального IP. Заблокировано трекеров: \(settings.totalBlockedTrackers + settings.totalBlockedRedirects).", "WebRTC blocking prevents real IP leaks. Total blocked: \(settings.totalBlockedTrackers + settings.totalBlockedRedirects)."))
                }

                // 5. APPEARANCE
                Section {
                    NavigationLink { personalizationSubmenu } label: {
                        compactRow("paintpalette.fill", settings.accentPalette.color,
                                   L10n.t("Оформление и обои", "Appearance & Wallpapers"),
                                   settings.themeMode.title, showChevron: false)
                    }
                    .listRowBackground(rowBg)
                } header: {
                    Text(L10n.t("ВНЕШНИЙ ВИД", "APPEARANCE"))
                }

                // 6. UPDATES & ABOUT
                Section {
                    Button { showUpdatesSheet = true } label: {
                        compactRow("arrow.down.app.fill", Color(hex: "30B866"),
                                   L10n.t("Обновления GitHub", "GitHub Updates"),
                                   updateChecker.hasUpdateBadge ? L10n.t("Новое", "New") : "V 1.0",
                                   valueAccent: updateChecker.hasUpdateBadge)
                    }
                    .listRowBackground(rowBg)

                    NavigationLink { aboutAppSubmenu } label: {
                        compactRow("info.circle.fill", Color(hex: "5E5CE6"),
                                   L10n.t("О приложении", "About"),
                                   "V 1.0", showChevron: false)
                    }
                    .listRowBackground(rowBg)

                    Button { showDiagnosticsSheet = true } label: {
                        safariNavRow("stethoscope", Color(hex: "636366"),
                                     L10n.t("Диагностика", "Diagnostics"), nil)
                    }
                    .listRowBackground(rowBg)
                } header: {
                    Text(L10n.t("О БРАУЗЕРЕ", "ABOUT"))
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(bg.ignoresSafeArea())
            .navigationTitle(L10n.t("Настройки", "Settings"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(settings.accentPalette.color)
                }
            }
            .sheet(isPresented: $showTorModal) { TorControlSheet(tor: tor, bridgeStore: bridgeStore, settings: settings, browser: browser) }
            .sheet(isPresented: $showBridgesModal) { BridgesView(bridgeStore: bridgeStore, tor: tor, settings: settings) }
            .sheet(isPresented: $showUpdatesSheet) { GitHubUpdatesSheet(settings: settings, tor: tor, checker: updateChecker) }
            .sheet(isPresented: $showDiagnosticsSheet) {
                NavigationStack {
                    DiagnosticsView(tor: tor, bridgeStore: bridgeStore, settings: settings)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button(L10n.t("Готово", "Done")) { showDiagnosticsSheet = false }
                            }
                        }
                }
                .preferredColorScheme(ThemePalette.colorScheme)
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }

    private func safariIcon(_ symbol: String, _ color: Color) -> some View {
        TelegramSquircleIcon(symbol: symbol, colors: [color], size: 29)
    }

    private func safariNavRow(_ symbol: String, _ color: Color, _ title: String, _ value: String?) -> some View {
        compactRow(symbol, color, title, value, showChevron: true)
    }

    private func compactRow(_ symbol: String, _ color: Color, _ title: String, _ value: String?, showChevron: Bool = true, valueAccent: Bool = false) -> some View {
        HStack(spacing: 12) {
            TelegramSquircleIcon(symbol: symbol, colors: [color], size: 29)
            Text(title)
                .font(ThemePalette.uiFont(15.5, weight: .regular))
                .foregroundStyle(textPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let value {
                if valueAccent {
                    Text(value)
                        .font(ThemePalette.uiFont(11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(Color(hex: "30B866")))
                } else {
                    Text(value)
                        .font(ThemePalette.uiFont(14.5))
                        .foregroundStyle(textSecondary)
                        .lineLimit(1)
                }
            }
            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary.opacity(0.5))
            }
        }
        .padding(.vertical, 1)
        .contentShape(Rectangle())
    }

    // MARK: - Submenus

    private var generalSettingsSubmenu: some View {
        Form {
            Section(L10n.t("Язык интерфейса", "Language")) {
                Picker(L10n.t("Язык", "Language"), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { lang in Text(lang.title).tag(lang) }
                }.pickerStyle(.segmented).listRowBackground(rowBg)
            }
            Section(L10n.t("Поиск и перевод", "Search & Translation")) {
                Picker(L10n.t("Поисковик", "Engine"), selection: $settings.defaultSearchEngine) {
                    ForEach(SearchEngine.selectableSearchEngines) { eng in Text("\(eng.title) \(eng.isOnion ? "(.onion)" : "")").tag(eng) }
                }.listRowBackground(rowBg)
                Picker(L10n.t("Язык перевода сайтов", "Translation language"), selection: $settings.translationTarget) {
                    ForEach(TranslationLanguage.allCases) { lang in Text("\(lang.title) (\(lang.shortCode))").tag(lang) }
                }.listRowBackground(rowBg)
            }
            Section(L10n.t("Сеть, Tor и мосты", "Network, Tor & Bridges")) {
                HStack {
                    Text(L10n.t("Внешний VPN", "External VPN"))
                    Spacer()
                    Text(tor.isExternalVPNActive
                         ? (tor.detectedVPNInterface.isEmpty ? L10n.t("Активен", "Active") : "\(L10n.t("Активен", "Active")) (\(tor.detectedVPNInterface))")
                         : L10n.t("Не обнаружен", "Not detected"))
                        .font(.system(size: 13.5))
                        .foregroundStyle(tor.isExternalVPNActive ? ThemePalette.online : .secondary)
                    Button {
                        Haptics.light()
                        tor.refreshVPNStatus()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(settings.accentPalette.color)
                    }
                    .buttonStyle(.plain)
                }.listRowBackground(rowBg)
                Picker(L10n.t("Страна выхода Tor", "Tor exit country"), selection: $settings.exitCountryCode) {
                    ForEach(TorCountryOption.presets) { opt in
                        Text("\(opt.flag) \(opt.code.isEmpty ? L10n.t("Авто", "Auto") : opt.name)").tag(opt.code)
                    }
                }.listRowBackground(rowBg)
                TextField(L10n.t("Исключить страны выхода (RU, BY)", "Exclude exit countries"), text: $settings.excludeCountries)
                    .autocorrectionDisabled().textInputAutocapitalization(.characters).listRowBackground(rowBg)
                Toggle(L10n.t("Автоподключение Tor при запуске", "Auto-connect Tor on launch"), isOn: $settings.autoConnectTor).listRowBackground(rowBg)
                Toggle(L10n.t("Авто-обновление мостов РФ", "Auto-update RU bridges"), isOn: $settings.autoUpdateBridges).listRowBackground(rowBg)
                Toggle(L10n.t("Предпочитать obfs4 (вместо WebTunnel)", "Prefer obfs4 over WebTunnel"), isOn: $settings.preferObfs4OverWebTunnel).listRowBackground(rowBg)
                Toggle(L10n.t("Авто-смена моста при зависании (40с)", "Auto-failover bridge on stall (40s)"), isOn: $settings.autoFailoverBridges).listRowBackground(rowBg)
                Toggle(L10n.t("Live Activity / Dynamic Island", "Live Activity / Dynamic Island"), isOn: $settings.liveActivityEnabled).listRowBackground(rowBg)
                Toggle(L10n.t("Kill-Switch (строго через Tor)", "Kill-Switch (fail-closed)"), isOn: $settings.failClosedKillSwitch).listRowBackground(rowBg)
                TextField(L10n.t("Свой URL списка мостов (опц.)", "Custom bridge feed URL (opt.)"), text: $settings.bridgeFeedURL)
                    .keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never).listRowBackground(rowBg)
            }
            Section(L10n.t("Медиа и страницы", "Media & Pages")) {
                Toggle(L10n.t("Кнопка скачивания в видеоплеере", "In-player video download button"), isOn: $settings.videoHUDEnabled).listRowBackground(rowBg)
                Toggle(L10n.t("Блокировать автовоспроизведение видео", "Block video autoplay"), isOn: $settings.blockAutoplay).listRowBackground(rowBg)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L10n.t("Масштаб страниц по умолчанию", "Default page zoom")).font(ThemePalette.uiFont(14.5))
                        Spacer()
                        Text("\(Int((settings.defaultPageZoom * 100).rounded()))%")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(settings.accentPalette.color)
                    }
                    Slider(value: $settings.defaultPageZoom, in: 0.85...1.25, step: 0.05)
                        .tint(settings.accentPalette.color)
                        .onChange(of: settings.defaultPageZoom) { _, newZoom in
                            browser.applyPageZoomCommand?(newZoom)
                        }
                }.listRowBackground(rowBg)
                Toggle(L10n.t("Предпросмотр ссылок (Peek)", "Link previews (Peek)"), isOn: $settings.linkPreviewsEnabled).listRowBackground(rowBg)
                Toggle(L10n.t("Свайп назад/вперёд по краю", "Edge swipe back/forward"), isOn: $settings.edgeSwipeNavigation).listRowBackground(rowBg)
                Toggle(L10n.t("Версия для ПК по умолчанию", "Desktop mode by default"), isOn: $settings.defaultDesktopMode).listRowBackground(rowBg)
            }
            Section(L10n.t("Поведение браузера", "Browser")) {
                Toggle(L10n.t("Скрывать панель при прокрутке", "Collapse bar on scroll"), isOn: $settings.autoHideBarOnScroll).listRowBackground(rowBg)
                Toggle(L10n.t("Свайп по капсуле меняет вкладки", "Swipe capsule to switch tabs"), isOn: $settings.swipeBarSwitchesTabs).listRowBackground(rowBg)
                Toggle(L10n.t("Тянуть вниз для обновления", "Pull to refresh"), isOn: $settings.pullToRefreshEnabled).listRowBackground(rowBg)
                Toggle(L10n.t("Восстанавливать вкладки", "Restore tabs"), isOn: $settings.restoreLastSession).listRowBackground(rowBg)
                Toggle(L10n.t("Карточка «Отчёт Tor» на главной", "Show Tor Report card"), isOn: $settings.showTorReportCard).listRowBackground(rowBg)
            }
            Section {
                Button(L10n.t("Вернуть стандартное избранное", "Restore default favorites")) { browser.resetDefaultFavorites() }.listRowBackground(rowBg)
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
            Section(L10n.t("Вид вкладок", "Tab Layout")) {
                Picker(L10n.t("Вид", "Layout"), selection: $settings.vaultViewStyle) {
                    ForEach(VaultViewStyle.allCases) { v in Text(v.title).tag(v) }
                }.listRowBackground(rowBg)
                Toggle(L10n.t("Сохранять авторизации и главы", "Persist logins & chapters"), isOn: $settings.vaultPersistCookies).listRowBackground(rowBg)
                Toggle(L10n.t("Размывать миниатюры", "Blur previews"), isOn: $settings.vaultBlurPreviews).listRowBackground(rowBg)
            }
            Section {
                Button(L10n.t("Очистить cookies папки", "Clear folder cookies"), role: .destructive) {
                    Task { await browser.wipeVaultCookiesOnly() }
                }.listRowBackground(rowBg)
            }
        }
        .scrollContentBackground(.hidden).background(bg.ignoresSafeArea())
        .navigationTitle(settings.neutralVaultLabel)
    }

    private var privacySettingsSubmenu: some View {
        Form {
            Section("AdBlock Premium") {
                Picker(L10n.t("Блокировщик рекламы", "Ad Blocker"), selection: $settings.adBlockMode) {
                    ForEach(AdBlockMode.allCases) { m in Text(m.title).tag(m) }
                }.listRowBackground(rowBg)
                Text(settings.adBlockMode.description).font(ThemePalette.uiFont(12)).foregroundStyle(.secondary).listRowBackground(rowBg)
                Toggle(L10n.t("Анти-редирект (блокировать авто-вкладки)", "Anti-Redirect (block ad tabs)"), isOn: $settings.antiRedirectEnabled).listRowBackground(rowBg)
                HStack {
                    Text(L10n.t("Заблокировано трекеров", "Blocked trackers"))
                    Spacer()
                    Text("\(settings.totalBlockedTrackers)").foregroundStyle(ThemePalette.online).font(.system(size: 13.5, design: .monospaced))
                }.listRowBackground(rowBg)
                HStack {
                    Text(L10n.t("Заблокировано редиректов", "Blocked redirects"))
                    Spacer()
                    Text("\(settings.totalBlockedRedirects)").foregroundStyle(ThemePalette.online).font(.system(size: 13.5, design: .monospaced))
                }.listRowBackground(rowBg)
                BlockedStatsSparklineCard(settings: settings)
                    .listRowBackground(rowBg)
            }
            Section(L10n.t("Cookie-баннеры (как в Safari)", "Cookie Banners (Safari-style)")) {
                Picker(L10n.t("Блокировка баннеров", "Cookie Banner Mode"), selection: $settings.cookieBannerMode) {
                    ForEach(CookieBannerMode.allCases) { c in Text(c.title).tag(c) }
                }.pickerStyle(.segmented).listRowBackground(rowBg)
            }
            Section(L10n.t("Защита страниц и данных", "Page & Data Protection")) {
                Picker(L10n.t("Уровень", "Level"), selection: $settings.securityLevel) {
                    ForEach(SecurityLevel.allCases) { lvl in Text(lvl.title).tag(lvl) }
                }.listRowBackground(rowBg)
                Toggle(L10n.t("Блокировка WebRTC (защита IP)", "Block WebRTC (IP leak shield)"), isOn: $settings.blockWebRTC).listRowBackground(rowBg)
                Toggle(L10n.t("HTTPS-Only (кроме .onion)", "HTTPS-Only (except .onion)"), isOn: $settings.httpsOnlyClearnet).listRowBackground(rowBg)
                Toggle(L10n.t("Скрывать отпечаток User-Agent", "Randomize User-Agent"), isOn: $settings.randomizeUserAgent).listRowBackground(rowBg)
                Toggle(L10n.t("Предлагать сохранять пароли", "Offer to save passwords"), isOn: $settings.offerSavePasswords).listRowBackground(rowBg)
                Toggle(L10n.t("Блокировать всплывающие окна", "Block popups"), isOn: $settings.blockPopups).listRowBackground(rowBg)
                Toggle(L10n.t("Спрашивать перед внешними app", "Confirm external apps"), isOn: $settings.confirmExternalApps).listRowBackground(rowBg)
                Toggle(L10n.t("Сохранять историю", "Save history"), isOn: $settings.saveHistory).listRowBackground(rowBg)
                Toggle(L10n.t("Очищать данные при выходе", "Clear data on exit"), isOn: $settings.clearDataOnExit).listRowBackground(rowBg)
                NavigationLink { siteRulesSubmenu } label: {
                    HStack {
                        Text(L10n.t("Правила для сайтов", "Per-site rules"))
                        Spacer()
                        Text("\(settings.sitePreferences.count)")
                            .font(.system(size: 13.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }.listRowBackground(rowBg)
            }
            Section(L10n.t("Очистка", "Wipe")) {
                Button(L10n.t("Очистить кэш, cookies и историю", "Clear cache, cookies & history"), role: .destructive) { showWipeConfirm = true }.listRowBackground(rowBg)
                Button(L10n.t("Полный сброс (с приватной папкой)", "Full wipe (with Private Folder)"), role: .destructive) { showFullWipeConfirm = true }.listRowBackground(rowBg)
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

    private var siteRulesSubmenu: some View {
        let hosts = settings.sitePreferences.keys.sorted()
        return List {
            if hosts.isEmpty {
                Text(L10n.t("Нет сохранённых правил для сайтов.", "No saved per-site rules."))
                    .foregroundStyle(.secondary)
                    .listRowBackground(rowBg)
            } else {
                ForEach(hosts, id: \.self) { host in
                    let pref = settings.sitePreferences[host]
                    let summaryParts: [String] = [
                        pref?.allowJavaScript == false ? "JS выкл" : nil,
                        pref?.desktopMode == true ? "ПК-версия" : nil,
                        pref?.pageZoom.map { "Масштаб \(Int(($0 * 100).rounded()))%" },
                        pref?.autoTranslateRU == true ? "Авто-перевод" : nil,
                        pref?.autoReaderMode == true ? "Чтение" : nil,
                        pref?.blockAutoplay == true ? "Без автовоспроизв." : nil,
                        pref?.adBlockOverride.map { "AdBlock: \($0.title)" },
                        pref?.cookieModeOverride.map { "Cookies: \($0.title)" },
                        pref?.antiRedirectEnabled == false ? "Редирект вкл" : nil
                    ].compactMap { $0 }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(host).font(ThemePalette.uiFont(14.5, weight: .semibold)).foregroundStyle(textPrimary)
                        Text(summaryParts.isEmpty ? L10n.t("Индивидуальные правила", "Custom overrides") : summaryParts.joined(separator: " • "))
                        .font(ThemePalette.uiFont(12))
                        .foregroundStyle(textSecondary)
                    }
                    .listRowBackground(rowBg)
                    .swipeActions {
                        Button(L10n.t("Удалить", "Delete"), role: .destructive) {
                            settings.sitePreferences.removeValue(forKey: host)
                        }
                    }
                }
                Section {
                    Button(L10n.t("Сбросить все правила", "Clear all rules"), role: .destructive) {
                        settings.sitePreferences.removeAll()
                    }.listRowBackground(rowBg)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(bg.ignoresSafeArea())
        .navigationTitle(L10n.t("Правила для сайтов", "Site Rules"))
    }

    private var personalizationSubmenu: some View {
        Form {
            Section {
                LiveThemeMiniPreview(settings: settings)
                    .listRowBackground(Color.clear)
            }

            Section(L10n.t("Тема и иконки", "Theme & Adaptive Icons")) {
                Picker(L10n.t("Тема", "Theme"), selection: $settings.themeMode) {
                    ForEach(AppThemeMode.allCases) { m in
                        Label(m.title, systemImage: m.systemImage).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(rowBg)
                Toggle(L10n.t("Высококонтрастный текст", "High-contrast text"), isOn: $settings.highContrastText).listRowBackground(rowBg)
            }

            Section(L10n.t("Цвет акцента", "Accent Color")) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 12) {
                    ForEach(AppAccentPalette.allCases) { pal in
                        let active = settings.accentPalette == pal
                        Button {
                            Haptics.selection()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                settings.accentPalette = pal
                            }
                        } label: {
                            VStack(spacing: 5) {
                                Circle()
                                    .fill(pal.color)
                                    .frame(width: 32, height: 32)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(active ? textPrimary : Color.clear, lineWidth: 2.2)
                                            .padding(-3)
                                    )
                                Text(pal.title)
                                    .font(ThemePalette.uiFont(10.5, weight: active ? .semibold : .regular))
                                    .foregroundStyle(textPrimary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
                .listRowBackground(rowBg)
            }

            Section(L10n.t("Чтение страниц", "Page Reading")) {
                Toggle(L10n.t("Тап по краям листает", "Tap left/right edge to scroll"), isOn: $settings.comicTapTurnPages)
                    .listRowBackground(rowBg)
            }

            Section(L10n.t("Иконка приложения", "App Icon")) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    ForEach(AlternateIconChoice.allCases) { choice in
                        let active = settings.selectedAppIcon == choice
                        Button {
                            Haptics.selection()
                            settings.applyAlternateIcon(choice)
                        } label: {
                            VStack(spacing: 6) {
                                ZStack(alignment: .topTrailing) {
                                    Image(choice.previewAsset)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 58, height: 58)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .strokeBorder(active ? settings.accentPalette.color : ThemePalette.hairline(), lineWidth: active ? 2.2 : 0.7)
                                        )
                                    if active {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 16))
                                            .foregroundStyle(.white, settings.accentPalette.color)
                                            .offset(x: 4, y: -4)
                                    }
                                }
                                Text(choice.title)
                                    .font(ThemePalette.uiFont(11, weight: active ? .semibold : .regular))
                                    .foregroundStyle(textPrimary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
                .listRowBackground(rowBg)
                TextField(L10n.t("Заголовок маскировки", "Disguise title"), text: $settings.disguiseLabel)
                    .listRowBackground(rowBg)
            }

            Section(L10n.t("Обои", "Wallpapers")) {
                NavigationLink { wallpaperSettingsSubmenu } label: {
                    compactRow("photo.fill", Color(hex: "0EA5A4"),
                               L10n.t("Обои, фото и стекло", "Wallpapers & Glass"),
                               settings.wallpaper.title, showChevron: false)
                }
                .listRowBackground(rowBg)
            }

            Section(L10n.t("Шрифт интерфейса и стекло", "UI Font & Glass")) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L10n.t("Толщина шрифта", "Font Weight")).font(ThemePalette.uiFont(14))
                        Spacer()
                        Text(settings.uiFontWeightTitle).font(ThemePalette.uiFont(13, weight: .semibold)).foregroundStyle(settings.accentPalette.color)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(settings.uiFontWeightLevel) },
                            set: { settings.uiFontWeightLevel = Int($0.rounded()) }
                        ),
                        in: 0...2,
                        step: 1
                    )
                }.listRowBackground(rowBg)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L10n.t("Масштаб текста UI", "UI Text Scale")).font(ThemePalette.uiFont(14))
                        Spacer()
                        Text("\(Int((settings.uiFontScale * 100).rounded()))%").font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(settings.accentPalette.color)
                    }
                    Slider(value: $settings.uiFontScale, in: 0.90...1.20, step: 0.05)
                }.listRowBackground(rowBg)

                VStack(alignment: .leading, spacing: 6) {
                    Text("\(L10n.t("Плотность стекла", "Glass Tint")): \(Int(settings.glassOpacity * 100))%").font(ThemePalette.uiFont(14))
                    Slider(value: $settings.glassOpacity, in: 0.25...0.92)
                }.listRowBackground(rowBg)

                VStack(alignment: .leading, spacing: 6) {
                    Text("\(L10n.t("Затемнение страниц", "Page Dimmer")): \(Int(settings.comicBrightnessDimmer * 100))%").font(ThemePalette.uiFont(14))
                    Slider(value: $settings.comicBrightnessDimmer, in: 0...0.6)
                }.listRowBackground(rowBg)
            }

            Section(L10n.t("Жест паники и отклик", "Panic Shake & Motion")) {
                Toggle(L10n.t("Встряхнуть iPhone → паника", "Shake iPhone → panic"), isOn: $settings.panicShakeEnabled).listRowBackground(rowBg)
                Toggle(L10n.t("Двойной тап по шапке → паника", "Double-tap header → panic"), isOn: $settings.doubleTapPanicAction).listRowBackground(rowBg)
                Toggle(L10n.t("Тактильный отклик (Haptics)", "Haptics"), isOn: $settings.hapticsEnabled).listRowBackground(rowBg)
                Toggle(L10n.t("Ускоренные анимации", "Reduced motion"), isOn: $settings.reducedMotionOverride).listRowBackground(rowBg)
            }
        }
        .scrollContentBackground(.hidden).background(bg.ignoresSafeArea())
        .navigationTitle(L10n.t("Персонализация", "Personalization"))
    }

    private var wallpaperSettingsSubmenu: some View {
        ScrollView {
            VStack(spacing: 16) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    HStack(spacing: 12) {
                        TelegramSquircleIcon(symbol: "photo.on.rectangle.angled", colors: [settings.accentPalette.color], size: 28)
                        Text(L10n.t("Выбрать свои обои из Фото", "Pick custom wallpaper from Photos"))
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(rowBg))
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
                                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(active ? settings.accentPalette.color : ThemePalette.hairline(), lineWidth: active ? 2.2 : 0.8))
                                    if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, settings.accentPalette.color).padding(8) }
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
                        Text("\(L10n.t("Размытие обоев", "Wallpaper blur")): \(Int(settings.wallpaperBlur)) pt").font(.system(size: 13.5)).foregroundStyle(textPrimary)
                        Slider(value: $settings.wallpaperBlur, in: 0...22, step: 1)
                    }
                    VStack(alignment: .leading) {
                        Text("\(L10n.t("Плотность стекла", "Glass tint")): \(Int(settings.glassOpacity * 100))%").font(.system(size: 13.5)).foregroundStyle(textPrimary)
                        Slider(value: $settings.glassOpacity, in: 0.25...0.92)
                    }
                }
                .padding(16).background(RoundedRectangle(cornerRadius: 14).fill(rowBg))
            }
            .padding(16)
        }
        .background(bg.ignoresSafeArea())
        .navigationTitle(L10n.t("Обои и стекло", "Wallpapers & Glass"))
    }

    private var aboutAppSubmenu: some View {
        let buildCommit = (Bundle.main.object(forInfoDictionaryKey: "DarkOnionBuildCommit") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let shortCommit = (buildCommit?.isEmpty == false) ? String(buildCommit!.prefix(7)) : "dev"

        return List {
            Section {
                VStack(spacing: 12) {
                    if let uiImg = UIImage(named: "IconPreviewObsidian") {
                        Image(uiImage: uiImg)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 76, height: 76)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Color.primary.opacity(0.12), lineWidth: 0.7)
                            )
                    } else {
                        OnionShieldGlyph(statusColor: settings.accentPalette.color, size: 60, isLight: ThemePalette.isLight, pulsing: false)
                    }
                    Text("DarkOnion")
                        .font(ThemePalette.uiFont(21, weight: .bold))
                        .foregroundStyle(textPrimary)
                    Text("V 1.0 • iOS")
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .listRowBackground(Color.clear)
            }

            Section(L10n.t("О ПРОЕКТЕ", "ABOUT")) {
                Text(L10n.t(
                    "Сделал Костя, студент. Захотелось нормальный быстрый браузер на iPhone с Tor, блокировщиком рекламы и без лишнего мусора.",
                    "Made by Kostya, a student. Wanted a fast, clean iPhone browser with built-in Tor, ad blocking, and no extra clutter."
                ))
                .font(ThemePalette.uiFont(14.5))
                .foregroundStyle(textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 2)
                .listRowBackground(rowBg)
            }

            Section(L10n.t("СБОРКА И ДВИЖОК", "BUILD & ENGINE")) {
                aboutInfoRow(L10n.t("Разработчик", "Developer"), L10n.t("Костя (студент)", "Kostya (student)"))
                aboutInfoRow(L10n.t("Версия", "Version"), "V 1.0")
                aboutInfoRow(L10n.t("Сборка", "Commit"), shortCommit)
                aboutInfoRow(L10n.t("Движок", "Engine"), "WKWebView (WebKit)")
                aboutInfoRow("Tor", "CTor 0.4.9.18")
            }

            Section(L10n.t("ИСХОДНЫЙ КОД", "SOURCE CODE")) {
                if let repoURL = URL(string: "https://github.com/NoRsKiKiT/DarkOnion") {
                    Link(destination: repoURL) {
                        HStack(spacing: 12) {
                            TelegramSquircleIcon(symbol: "chevron.left.forwardslash.chevron.right", colors: [Color(hex: "30363D")], size: 28)
                            Text("GitHub • NoRsKiKiT/DarkOnion")
                                .font(ThemePalette.uiFont(15))
                                .foregroundStyle(textPrimary)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(textSecondary)
                        }
                    }
                    .listRowBackground(rowBg)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .background(bg.ignoresSafeArea())
        .navigationTitle(L10n.t("О приложении", "About"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func aboutInfoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(ThemePalette.uiFont(15))
                .foregroundStyle(textPrimary)
            Spacer(minLength: 10)
            Text(value)
                .font(.system(size: 13.5, design: .monospaced))
                .foregroundStyle(textSecondary)
                .lineLimit(1)
        }
        .listRowBackground(rowBg)
    }
}

private struct DiagnosticsView: View {
    @ObservedObject var tor: TorManager
    @ObservedObject var bridgeStore: BridgeStore
    @ObservedObject var settings: AppSettings

    var body: some View {
        List {
            Section(L10n.t("Компоненты", "Components")) {
                infoRow("DarkOnion", "V 1.0 (build 1)")
                infoRow("Tor", "0.4.9.18 (CTor)")
                infoRow("Transports", "Lyrebird 0.10.1 / Snowflake 2.15.4")
                infoRow(L10n.t("Сеть", "Network"), tor.currentNetworkKind.title)
                infoRow(
                    L10n.t("Внешний VPN", "External VPN"),
                    tor.isExternalVPNActive
                        ? "\(tor.detectedVPNInterface.isEmpty ? L10n.t("Активен", "Active") : tor.detectedVPNInterface) (\(tor.vpnDetectionReason))"
                        : L10n.t("Не обнаружен", "Not detected")
                )
                Button {
                    Haptics.light()
                    tor.refreshVPNStatus()
                } label: {
                    HStack {
                        Text(L10n.t("Перепроверить статус VPN", "Re-check VPN status"))
                            .foregroundStyle(settings.accentPalette.color)
                        Spacer()
                        Image(systemName: "arrow.clockwise").foregroundStyle(settings.accentPalette.color)
                    }
                }.listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                infoRow("AdBlock", settings.adBlockMode.title)
                infoRow(L10n.t("Трекеров блок.", "Trackers blocked"), "\(settings.totalBlockedTrackers)")
                infoRow(L10n.t("Редиректов блок.", "Redirects blocked"), "\(settings.totalBlockedRedirects)")
                infoRow(L10n.t("Мостов в базе", "Bridges"), "\(bridgeStore.bridges.count)")
                infoRow(L10n.t("Шрифт UI", "UI Font"), "\(settings.uiFontWeightTitle) • \(Int((settings.uiFontScale * 100).rounded()))%")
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

private struct GitHubUpdatesSheet: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var tor: TorManager
    @ObservedObject var checker: UpdateCheckerService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var bg: Color { ThemePalette.background(mode: settings.themeMode) }
    private var rowBg: Color { ThemePalette.surface(mode: settings.themeMode) }
    private var textPrimary: Color { ThemePalette.primaryText(highContrast: settings.highContrastText) }
    private var textSecondary: Color { ThemePalette.secondaryText(highContrast: settings.highContrastText) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        TelegramSquircleIcon(symbol: statusSymbol, colors: [statusColor], size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(statusTitle)
                                .font(ThemePalette.uiFont(15.5, weight: .semibold))
                                .foregroundStyle(textPrimary)
                            Text(statusSubtitle)
                                .font(ThemePalette.uiFont(12.5))
                                .foregroundStyle(textSecondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 4)
                        if checker.state == .checking { ProgressView() }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(rowBg)
                }

                Section(L10n.t("УСТАНОВЛЕННАЯ СБОРКА", "INSTALLED BUILD")) {
                    row(L10n.t("Версия", "Version"), "V 1.0")
                    row(L10n.t("Коммит", "Commit"), checker.installedCommitSHA)
                    row(L10n.t("Дата сборки", "Build Date"), checker.formattedInstalledBuildDate)
                }

                if let info = currentInfo {
                    Section(L10n.t("ПОСЛЕДНИЙ РЕЛИЗ GITHUB", "LATEST GITHUB RELEASE")) {
                        row(L10n.t("Коммит релиза", "Release Commit"), info.releaseCommitSHA)
                        row(L10n.t("Размер IPA", "IPA Size"), info.formattedSize)
                        if !info.releaseNotes.isEmpty {
                            Text(info.releaseNotes)
                                .font(ThemePalette.uiFont(12.5))
                                .foregroundStyle(textSecondary)
                                .listRowBackground(rowBg)
                        }
                        if let ipaURL = info.ipaDownloadURL {
                            Button {
                                Haptics.medium()
                                openURL(ipaURL)
                            } label: {
                                HStack(spacing: 12) {
                                    TelegramSquircleIcon(symbol: "arrow.down.circle.fill", colors: [Color(hex: "30B866")], size: 28)
                                    Text(L10n.t("Скачать DarkOnion.ipa", "Download DarkOnion.ipa"))
                                        .font(ThemePalette.uiFont(15, weight: .medium))
                                        .foregroundStyle(textPrimary)
                                    Spacer()
                                    Text(info.formattedSize)
                                        .font(.system(size: 12.5, design: .monospaced))
                                        .foregroundStyle(textSecondary)
                                }
                            }
                            .listRowBackground(rowBg)
                        }
                        Button { openURL(info.releasePageURL) } label: {
                            HStack(spacing: 12) {
                                TelegramSquircleIcon(symbol: "safari.fill", colors: [Color(hex: "0A84FF")], size: 28)
                                Text(L10n.t("Открыть GitHub Releases", "Open GitHub Releases"))
                                    .font(ThemePalette.uiFont(15))
                                    .foregroundStyle(textPrimary)
                                Spacer()
                                Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                            }
                        }
                        .listRowBackground(rowBg)
                    }
                }

                Section {
                    Toggle(L10n.t("Проверять через Tor", "Check via Tor"), isOn: $settings.updateCheckViaTor)
                        .listRowBackground(rowBg)
                    Button {
                        Haptics.light()
                        Task { await checker.checkForUpdates(useTorProxy: settings.updateCheckViaTor) }
                    } label: {
                        HStack {
                            Spacer()
                            if checker.state == .checking { ProgressView().padding(.trailing, 6) }
                            Text(L10n.t("Проверить сейчас", "Check Now"))
                                .font(ThemePalette.uiFont(15.5, weight: .semibold))
                                .foregroundStyle(Color(hex: "0A84FF"))
                            Spacer()
                        }
                    }
                    .disabled(checker.state == .checking)
                    .listRowBackground(rowBg)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .scrollContentBackground(.hidden)
            .background(bg.ignoresSafeArea())
            .navigationTitle(L10n.t("Обновления", "Updates"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(textPrimary)
                }
            }
            .task {
                if checker.state == .idle {
                    await checker.checkForUpdates(useTorProxy: settings.updateCheckViaTor)
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }

    private var currentInfo: GitHubUpdateInfo? {
        switch checker.state {
        case .upToDate(let info), .updateAvailable(let info): return info
        default: return nil
        }
    }

    private var statusColor: Color {
        switch checker.state {
        case .updateAvailable: return Color(hex: "30B866")
        case .upToDate: return Color(hex: "0A84FF")
        case .failed: return Color(hex: "E5484D")
        default: return Color(hex: "636366")
        }
    }

    private var statusSymbol: String {
        switch checker.state {
        case .updateAvailable: return "arrow.down.app.fill"
        case .upToDate: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        default: return "arrow.triangle.2.circlepath"
        }
    }

    private var statusTitle: String {
        switch checker.state {
        case .idle: return L10n.t("Проверка GitHub", "GitHub Check")
        case .checking: return L10n.t("Проверяю…", "Checking…")
        case .upToDate: return L10n.t("Свежая сборка", "Up to date")
        case .updateAvailable: return L10n.t("Доступно обновление V 1.0", "New V 1.0 build")
        case .failed: return L10n.t("Ошибка проверки", "Check failed")
        }
    }

    private var statusSubtitle: String {
        switch checker.state {
        case .idle: return checker.ownerRepo
        case .checking: return checker.ownerRepo
        case .upToDate(let info): return info.formattedDate
        case .updateAvailable(let info): return "\(info.releaseCommitSHA) • \(info.formattedSize)"
        case .failed(let msg): return msg
        }
    }

    private func row(_ key: String, _ val: String) -> some View {
        HStack {
            Text(key).font(ThemePalette.uiFont(14.5)).foregroundStyle(textPrimary)
            Spacer()
            Text(val).font(.system(size: 13.5, design: .monospaced)).foregroundStyle(textSecondary).lineLimit(1)
        }
        .listRowBackground(rowBg)
    }
}

private struct BlockedStatsSparklineCard: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        let series = settings.last7DaysBlockedSeries()
        let todayCount = series.last?.count ?? 0
        let weekTotal = series.reduce(0) { $0 + $1.count }
        let maxVal = max(1, series.map(\.count).max() ?? 1)
        let accent = ThemePalette.online
        let secondary = ThemePalette.secondaryText(highContrast: true)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.t("Заблокировано за 7 дней", "Blocked (Last 7 Days)"))
                    .font(ThemePalette.uiFont(12.5, weight: .semibold))
                    .foregroundStyle(secondary)
                Spacer()
                Text(L10n.t("Сегодня: \(todayCount) • Неделя: \(weekTotal)", "Today: \(todayCount) • 7d: \(weekTotal)"))
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(accent)
            }

            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height - 14
                let stepX = series.count > 1 ? w / CGFloat(series.count - 1) : w
                let points: [CGPoint] = series.enumerated().map { idx, item in
                    let x = CGFloat(idx) * stepX
                    let ratio = CGFloat(item.count) / CGFloat(maxVal)
                    let y = h - ratio * (h - 6) - 3
                    return CGPoint(x: x, y: y)
                }

                ZStack(alignment: .bottomLeading) {
                    if points.count >= 2 {
                        Path { p in
                            p.move(to: CGPoint(x: points[0].x, y: h))
                            for pt in points { p.addLine(to: pt) }
                            p.addLine(to: CGPoint(x: points.last!.x, y: h))
                            p.closeSubpath()
                        }
                        .fill(LinearGradient(colors: [accent.opacity(0.28), accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))

                        Path { p in
                            p.move(to: points[0])
                            for pt in points.dropFirst() { p.addLine(to: pt) }
                        }
                        .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                        ForEach(Array(points.enumerated()), id: \.offset) { idx, pt in
                            Circle()
                                .fill(idx == points.count - 1 ? accent : accent.opacity(0.7))
                                .frame(width: idx == points.count - 1 ? 6 : 4, height: idx == points.count - 1 ? 6 : 4)
                                .position(pt)
                        }
                    }

                    HStack(spacing: 0) {
                        ForEach(Array(series.enumerated()), id: \.offset) { _, item in
                            Text(item.label)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(secondary.opacity(0.8))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 12)
                }
            }
            .frame(height: 62)
        }
        .padding(.vertical, 6)
    }
}
