import SwiftUI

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

    private func matches(_ text: String) -> Bool {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return true }
        return text.lowercased().contains(q)
    }

    var body: some View {
        NavigationStack {
            List {
                // GROUP 1: Network & Connectivity
                if matches("tor onion мосты пинг vpn сеть прокси socks5") {
                    Section("СЕТЬ И ПОДКЛЮЧЕНИЕ") {
                        Button {
                            showTorModal = true
                        } label: {
                            settingsRow(
                                symbol: "shield.lefthalf.filled",
                                colors: [Color(hex: "9333EA"), Color(hex: "581C87")],
                                title: "Tor и сеть Onion",
                                subtitle: nil,
                                value: tor.phase.isConnected ? "Подключён • \(settings.torMode.shortLabel)" : tor.phase.statusText
                            )
                        }
                        .listRowBackground(rowBg)

                        Button {
                            showBridgesModal = true
                        } label: {
                            settingsRow(
                                symbol: "antenna.radiowaves.left.and.right",
                                colors: [Color(hex: "38BDF8"), Color(hex: "0284C7")],
                                title: "Мосты и тест пинга",
                                subtitle: nil,
                                value: "\(bridgeStore.bridges.count) шт."
                            )
                        }
                        .listRowBackground(rowBg)

                        NavigationLink {
                            vpnSettingsSubmenu
                        } label: {
                            settingsRow(
                                symbol: "checkmark.shield.fill",
                                colors: [Color(hex: "34D399"), Color(hex: "059669")],
                                title: "Совместимость с VPN",
                                subtitle: nil,
                                value: tor.isExternalVPNActive ? "Активен" : "Ожидание",
                                showChevron: false
                            )
                        }
                        .listRowBackground(rowBg)
                    }
                }

                // GROUP 2: Browser & Privacy
                if matches("основные поиск вкладки porno face id приватность защита трекеры") {
                    Section("БРАУЗЕР И ПРИВАТНОСТЬ") {
                        NavigationLink {
                            generalSettingsSubmenu
                        } label: {
                            settingsRow(
                                symbol: "globe",
                                colors: [Color(hex: "3B82F6"), Color(hex: "1D4ED8")],
                                title: "Основные",
                                subtitle: "Поисковик, жесты, загрузки",
                                value: settings.defaultSearchEngine.title,
                                showChevron: false
                            )
                        }
                        .listRowBackground(rowBg)

                        NavigationLink {
                            vaultSettingsSubmenu
                        } label: {
                            settingsRow(
                                symbol: "faceid",
                                colors: [Color(hex: "FB923C"), Color(hex: "C2410C")],
                                title: "Вкладки и папка \(settings.effectiveVaultName)",
                                subtitle: nil,
                                value: settings.vaultFaceIDEnabled ? "Face ID" : "Открыто",
                                showChevron: false
                            )
                        }
                        .listRowBackground(rowBg)

                        NavigationLink {
                            privacySettingsSubmenu
                        } label: {
                            settingsRow(
                                symbol: "hand.raised.fill",
                                colors: [Color(hex: "F87171"), Color(hex: "B91C1C")],
                                title: "Приватность и защита",
                                subtitle: "Блокировка рекламы, очистка",
                                value: settings.securityLevel.title,
                                showChevron: false
                            )
                        }
                        .listRowBackground(rowBg)
                    }
                }

                // GROUP 3: Personalization
                if matches("oled черный тема обои стекло иконки панель кастомизация") {
                    Section("ПЕРСОНАЛИЗАЦИЯ") {
                        NavigationLink {
                            oledThemeSubmenu
                        } label: {
                            settingsRow(
                                symbol: "paintpalette.fill",
                                colors: [Color(hex: "C084FC"), Color(hex: "6366F1")],
                                title: "OLED Pure Black и тема",
                                subtitle: nil,
                                value: settings.pureOLEDBlack ? "Чёрный" : "Графит",
                                showChevron: false
                            )
                        }
                        .listRowBackground(rowBg)

                        NavigationLink {
                            wallpaperSettingsSubmenu
                        } label: {
                            settingsRow(
                                symbol: "photo.fill",
                                colors: [Color(hex: "2DD4BF"), Color(hex: "0F766E")],
                                title: "Обои и стекло",
                                subtitle: nil,
                                value: settings.wallpaper.title,
                                showChevron: false
                            )
                        }
                        .listRowBackground(rowBg)

                        NavigationLink {
                            appIconSettingsSubmenu
                        } label: {
                            settingsRow(
                                symbol: "square.grid.2x2.fill",
                                colors: [Color(hex: "FBBF24"), Color(hex: "D97706")],
                                title: "Иконка и панель",
                                subtitle: nil,
                                value: settings.selectedAppIcon.title,
                                showChevron: false
                            )
                        }
                        .listRowBackground(rowBg)
                    }
                }

                // GROUP 4: Diagnostics & Data
                if matches("закладки загрузки история диагностика darkonion о приложении") {
                    Section("ДАННЫЕ И О ПРИЛОЖЕНИИ") {
                        NavigationLink {
                            DiagnosticsView(tor: tor, bridgeStore: bridgeStore, settings: settings)
                        } label: {
                            settingsRow(
                                symbol: "stethoscope",
                                colors: [Color(hex: "64748B"), Color(hex: "334155")],
                                title: "Диагностика DarkOnion",
                                subtitle: nil,
                                value: "v1.0",
                                showChevron: false
                            )
                        }
                        .listRowBackground(rowBg)
                    }
                }

                Section {
                    HStack {
                        Spacer()
                        Text("DarkOnion iOS v1.0 • Pure OLED • Tor + PT")
                            .font(.system(size: 12))
                            .foregroundStyle(ThemePalette.secondaryText(highContrast: true).opacity(0.65))
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
            .searchable(text: $searchText, prompt: "Поиск по настройкам")
            .navigationTitle("Настройки")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                }
            }
            .sheet(isPresented: $showTorModal) {
                TorControlSheet(tor: tor, bridgeStore: bridgeStore, settings: settings, browser: browser)
            }
            .sheet(isPresented: $showBridgesModal) {
                BridgesView(bridgeStore: bridgeStore, tor: tor, settings: settings)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var rowBg: Color {
        ThemePalette.surface(pureOLED: settings.pureOLEDBlack)
    }

    private func settingsRow(symbol: String, colors: [Color], title: String, subtitle: String?, value: String?, showChevron: Bool = true) -> some View {
        HStack(spacing: 13) {
            TelegramSquircleIcon(symbol: symbol, colors: colors, size: 32)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(ThemePalette.primaryText(highContrast: settings.highContrastText))
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(.system(size: 14))
                    .foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText))
                    .lineLimit(1)
            }
            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.32))
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - Submenus

    private var vpnSettingsSubmenu: some View {
        Form {
            Section("Состояние сети") {
                HStack {
                    Text("Внешний VPN")
                    Spacer()
                    Text(tor.isExternalVPNActive ? "Обнаружен" : "Не обнаружен")
                        .foregroundStyle(tor.isExternalVPNActive ? ThemePalette.online : .secondary)
                }
                .listRowBackground(rowBg)
                Toggle("Автоподключение Tor при запуске", isOn: $settings.autoConnectTor)
                    .listRowBackground(rowBg)
                Toggle("Kill-Switch (не выпускать без Tor)", isOn: $settings.failClosedKillSwitch)
                    .listRowBackground(rowBg)
            }
            Section("Рекомендация") {
                Text("Если вы сначала включаете сторонний VPN, оставьте режим «Авто» или «Поверх VPN». DarkOnion пропустит лишний слой obfs4 и подключится к .onion максимально быстро.")
                    .font(.system(size: 13))
                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                    .listRowBackground(rowBg)
            }
            Section("Страна выхода (необяз.)") {
                TextField("Код страны, напр. NL или DE", text: $settings.exitCountryCode)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                    .listRowBackground(rowBg)
            }
        }
        .scrollContentBackground(.hidden)
        .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
        .navigationTitle("VPN и Tor")
    }

    private var generalSettingsSubmenu: some View {
        Form {
            Section("Поиск по умолчанию") {
                Picker("Поисковик", selection: $settings.defaultSearchEngine) {
                    ForEach(SearchEngine.allCases) { eng in
                        Text("\(eng.title) \(eng.isOnion ? "(.onion)" : "")").tag(eng)
                    }
                }
                .listRowBackground(rowBg)
            }
            Section("Поведение браузера") {
                Toggle("Скрывать панель при прокрутке", isOn: $settings.autoHideBarOnScroll).listRowBackground(rowBg)
                Toggle("Свайп по капсуле меняет вкладки", isOn: $settings.swipeBarSwitchesTabs).listRowBackground(rowBg)
                Toggle("Тянуть вниз для обновления", isOn: $settings.pullToRefreshEnabled).listRowBackground(rowBg)
                Toggle("Версия для ПК по умолчанию", isOn: $settings.defaultDesktopMode).listRowBackground(rowBg)
                Toggle("Восстанавливать прошлые вкладки", isOn: $settings.restoreLastSession).listRowBackground(rowBg)
                Toggle("Двойной тап — новая цепочка", isOn: $settings.doubleTapPanicAction).listRowBackground(rowBg)
                Toggle("Карточка «Отчёт Tor» на главной", isOn: $settings.showTorReportCard).listRowBackground(rowBg)
            }
            Section("Избранное") {
                Button("Вернуть 6 поисковиков Tor") {
                    browser.resetDefaultFavorites()
                }
                .listRowBackground(rowBg)
            }
        }
        .scrollContentBackground(.hidden)
        .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
        .navigationTitle("Основные")
    }

    private var vaultSettingsSubmenu: some View {
        Form {
            Section("Защита папки") {
                TextField("Название папки", text: $settings.vaultName)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .listRowBackground(rowBg)
                Toggle("Защита Face ID / Код-пароль", isOn: $settings.vaultFaceIDEnabled)
                    .listRowBackground(rowBg)
                Picker("Автоблокировка", selection: $settings.vaultAutoLockTimeout) {
                    ForEach(AutoLockTimeout.allCases) { t in
                        Text(t.title).tag(t)
                    }
                }
                .listRowBackground(rowBg)
                Toggle("Размывать экран в списке приложений", isOn: $settings.appSwitcherPrivacyBlur)
                    .listRowBackground(rowBg)
            }
            Section("Комиксы и видео") {
                Picker("Вид по умолчанию", selection: $settings.vaultViewStyle) {
                    ForEach(VaultViewStyle.allCases) { v in Text(v.title).tag(v) }
                }
                .listRowBackground(rowBg)
                Toggle("Сохранять авторизации и главы", isOn: $settings.vaultPersistCookies)
                    .listRowBackground(rowBg)
                Toggle("Скрывать миниатюры размытием", isOn: $settings.vaultBlurPreviews)
                    .listRowBackground(rowBg)
            }
            Section {
                Button("Очистить cookies папки", role: .destructive) {
                    Task { await browser.wipeVaultCookiesOnly() }
                }
                .listRowBackground(rowBg)
            }
        }
        .scrollContentBackground(.hidden)
        .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
        .navigationTitle("Папка \(settings.effectiveVaultName)")
    }

    private var privacySettingsSubmenu: some View {
        Form {
            Section("Защита страниц") {
                Toggle("Блокировщик рекламы и трекеров", isOn: $settings.contentBlockerEnabled)
                    .listRowBackground(rowBg)
                Picker("Уровень защиты", selection: $settings.securityLevel) {
                    ForEach(SecurityLevel.allCases) { lvl in
                        Text(lvl.title).tag(lvl)
                    }
                }
                .listRowBackground(rowBg)
                Text(settings.securityLevel.description)
                    .font(.system(size: 12))
                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                    .listRowBackground(rowBg)
                Toggle("Блокировать всплывающие окна", isOn: $settings.blockPopups).listRowBackground(rowBg)
                Toggle("Спрашивать перед выходом в другие apps", isOn: $settings.confirmExternalApps).listRowBackground(rowBg)
                Toggle("Сохранять историю посещений", isOn: $settings.saveHistory).listRowBackground(rowBg)
            }
            Section("Очистка данных") {
                Button("Очистить кэш, cookies и историю", role: .destructive) {
                    showWipeConfirm = true
                }
                .listRowBackground(rowBg)
                Button("Полный сброс (включая папку \(settings.effectiveVaultName))", role: .destructive) {
                    showFullWipeConfirm = true
                }
                .listRowBackground(rowBg)
            }
        }
        .scrollContentBackground(.hidden)
        .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
        .navigationTitle("Приватность")
        .confirmationDialog("Очистить cookies, кэш и историю?", isPresented: $showWipeConfirm, titleVisibility: .visible) {
            Button("Очистить", role: .destructive) {
                Task { await browser.wipeAllBrowsingData(includeVault: false) }
            }
            Button("Отмена", role: .cancel) {}
        }
        .confirmationDialog("Удалить ВСЕ данные, включая папку «\(settings.effectiveVaultName)»?", isPresented: $showFullWipeConfirm, titleVisibility: .visible) {
            Button("Удалить всё", role: .destructive) {
                Task { await browser.wipeAllBrowsingData(includeVault: true) }
            }
            Button("Отмена", role: .cancel) {}
        }
    }

    private var oledThemeSubmenu: some View {
        Form {
            Section("OLED-дисплей") {
                Toggle("Натуральный чёрный (#000000)", isOn: $settings.pureOLEDBlack).listRowBackground(rowBg)
                Toggle("Высококонтрастный текст", isOn: $settings.highContrastText).listRowBackground(rowBg)
                Toggle("Принудительная тёмная тема сайтов", isOn: $settings.forceDarkWebsites).listRowBackground(rowBg)
                VStack(alignment: .leading) {
                    Text("Затемнение страниц / комиксов: \(Int(settings.comicBrightnessDimmer * 100))%")
                        .font(.system(size: 13.5))
                    Slider(value: $settings.comicBrightnessDimmer, in: 0...0.6)
                        .tint(.white)
                }
                .listRowBackground(rowBg)
            }
            Section("Акцент") {
                ForEach(AppAccentPalette.allCases) { accent in
                    Button {
                        Haptics.selection()
                        settings.accentPalette = accent
                    } label: {
                        HStack {
                            Circle().fill(accent.color).frame(width: 22, height: 22)
                            Text(accent.title).foregroundStyle(.white)
                            Spacer()
                            if settings.accentPalette == accent {
                                Image(systemName: "checkmark").foregroundStyle(accent.color)
                            }
                        }
                    }
                    .listRowBackground(rowBg)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
        .navigationTitle("OLED и тема")
    }

    private var wallpaperSettingsSubmenu: some View {
        ScrollView {
            VStack(spacing: 16) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                    ForEach(WallpaperOption.allCases) { wp in
                        let active = settings.wallpaper == wp
                        Button {
                            Haptics.selection()
                            settings.wallpaper = wp
                        } label: {
                            VStack(spacing: 8) {
                                ZStack(alignment: .topTrailing) {
                                    Group {
                                        if wp == .pureBlack {
                                            Color.black
                                        } else {
                                            Image(wp.rawValue)
                                                .resizable()
                                                .scaledToFill()
                                        }
                                    }
                                    .frame(height: 170)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(active ? Color.white : ThemePalette.hairline(), lineWidth: active ? 2.2 : 0.8)
                                    )
                                    if active {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.white, .black)
                                            .padding(8)
                                    }
                                }
                                Text(wp.title)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text(wp.subtitle)
                                    .font(.system(size: 11))
                                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(LiquidPressStyle())
                    }
                }

                VStack(spacing: 14) {
                    VStack(alignment: .leading) {
                        Text("Яркость обоев: \(Int(settings.wallpaperOpacity * 100))%")
                            .font(.system(size: 13.5, weight: .medium)).foregroundStyle(.white)
                        Slider(value: $settings.wallpaperOpacity, in: 0.25...1.0).tint(.white)
                    }
                    VStack(alignment: .leading) {
                        Text("Плотность жидкого стекла: \(Int(settings.glassOpacity * 100))%")
                            .font(.system(size: 13.5, weight: .medium)).foregroundStyle(.white)
                        Slider(value: $settings.glassOpacity, in: 0.25...0.92).tint(.white)
                    }
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 16).fill(rowBg))
            }
            .padding(16)
        }
        .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
        .navigationTitle("Обои и стекло")
    }

    private var appIconSettingsSubmenu: some View {
        Form {
            Section("Иконка на экране «Домой»") {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    ForEach(AlternateIconChoice.allCases) { choice in
                        let active = settings.selectedAppIcon == choice
                        Button {
                            Haptics.selection()
                            settings.applyAlternateIcon(choice)
                        } label: {
                            VStack(spacing: 6) {
                                Image(choice.previewAsset)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 60, height: 60)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(active ? Color.white : ThemePalette.hairline(), lineWidth: active ? 2 : 0.7)
                                    )
                                Text(choice.title)
                                    .font(.system(size: 11.5, weight: active ? .bold : .medium))
                                    .foregroundStyle(.white)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
                .listRowBackground(rowBg)
            }
            Section("Отклик и анимации") {
                Toggle("Тактильный отклик (Haptics)", isOn: $settings.hapticsEnabled).listRowBackground(rowBg)
                Toggle("Ускоренные анимации", isOn: $settings.reducedMotionOverride).listRowBackground(rowBg)
            }
        }
        .scrollContentBackground(.hidden)
        .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
        .navigationTitle("Иконка и панель")
    }
}

private struct DiagnosticsView: View {
    @ObservedObject var tor: TorManager
    @ObservedObject var bridgeStore: BridgeStore
    @ObservedObject var settings: AppSettings

    var body: some View {
        List {
            Section("Компоненты") {
                infoRow("Ядро Tor", "0.4.9.18 (CTor)")
                infoRow("Pluggable Transports", "Lyrebird 0.10.1 / Snowflake 2.15.4")
                infoRow("Статус Tor", tor.phase.statusText)
                infoRow("Внешний VPN", tor.isExternalVPNActive ? "Обнаружен" : "Нет")
                infoRow("SOCKS5 порт", tor.socksPort > 0 ? "\(tor.socksPort)" : "—")
                infoRow("Мостов в базе", "\(bridgeStore.bridges.count)")
                infoRow("Face ID / Биометрия", VaultAuthManager.shared.biometryLabel)
                infoRow("Экран", "\(Int(UIScreen.main.bounds.width))×\(Int(UIScreen.main.bounds.height)) pt")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
        .navigationTitle("Диагностика")
    }

    private func infoRow(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key).foregroundStyle(.white)
            Spacer()
            Text(value).foregroundStyle(.secondary).font(.system(size: 13.5, design: .monospaced))
        }
        .listRowBackground(ThemePalette.surface(pureOLED: settings.pureOLEDBlack))
    }
}
