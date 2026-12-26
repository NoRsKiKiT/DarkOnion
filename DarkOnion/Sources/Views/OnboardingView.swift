import SwiftUI
import PhotosUI

struct OnboardingView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var tor: TorManager
    @ObservedObject var browser: BrowserStore

    @State private var step: Int = 0
    @State private var selectedPhotoItem: PhotosPickerItem?
    @Namespace private var langNamespace

    private var isLight: Bool { settings.themeMode == .light }
    private var primary: Color { ThemePalette.primaryText(highContrast: true) }
    private var secondary: Color { ThemePalette.secondaryText(highContrast: true) }
    private var cardBg: Color { ThemePalette.surface(mode: settings.themeMode) }

    var body: some View {
        VStack(spacing: 0) {
            // Progress Dots + Skip
            HStack {
                HStack(spacing: 7) {
                    ForEach(0..<3, id: \.self) { idx in
                        Capsule()
                            .fill(idx == step ? (isLight ? Color.black : Color.white) : primary.opacity(0.22))
                            .frame(width: idx == step ? 24 : 7, height: 7)
                            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: step)
                    }
                }
                Spacer()
                if step < 2 {
                    Button(L10n.t("Пропустить", "Skip")) {
                        finishOnboarding()
                    }
                    .font(ThemePalette.uiFont(14, weight: .medium))
                    .foregroundStyle(secondary)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 12)

            // Step Content (no UIPageViewController so vertical ScrollView always scrolls cleanly)
            Group {
                switch step {
                case 0:
                    stepWelcome
                        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
                case 1:
                    stepAppearance
                        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
                default:
                    stepSetup
                        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .animation(.spring(response: 0.36, dampingFraction: 0.86), value: step)
            .animation(.easeInOut(duration: 0.36), value: settings.language)

            // Bottom Navigation Action Bar
            HStack(spacing: 12) {
                if step > 0 {
                    Button {
                        Haptics.light()
                        withAnimation { step -= 1 }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(primary)
                            .frame(width: 52, height: 52)
                            .background(LiquidGlassBackground(shape: Circle(), tintOpacity: settings.glassOpacity, interactive: true))
                    }
                    .buttonStyle(LiquidPressStyle())
                }

                Button {
                    Haptics.medium()
                    if step < 2 {
                        withAnimation { step += 1 }
                    } else {
                        finishOnboarding()
                    }
                } label: {
                    Text(step < 2 ? L10n.t("Далее", "Continue") : L10n.t("Начать пользоваться", "Start Browsing"))
                        .font(ThemePalette.uiFont(16, weight: .bold))
                        .foregroundStyle(isLight ? .white : .black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Capsule().fill(isLight ? Color.black : Color.white))
                        .contentTransition(.opacity)
                }
                .buttonStyle(LiquidPressStyle())
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 14)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { WallpaperBackdrop(settings: settings) }
        .preferredColorScheme(ThemePalette.colorScheme)
    }

    // MARK: - Step 1: Welcome & Language

    private var stepWelcome: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 20) {
                Spacer(minLength: 10)

                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: [ThemePalette.online.opacity(0.26), .clear], center: .center, startRadius: 8, endRadius: 80))
                        .frame(width: 132, height: 132)
                    OnionShieldGlyph(statusColor: ThemePalette.online, size: 62, isLight: isLight, pulsing: true)
                }

                VStack(spacing: 8) {
                    Text(L10n.t("Добро пожаловать в DarkOnion", "Welcome to DarkOnion"))
                        .font(ThemePalette.uiFont(27, weight: .bold))
                        .foregroundStyle(primary)
                        .multilineTextAlignment(.center)
                        .contentTransition(.opacity)
                    Text(L10n.t("Личный приватный браузер V 1.0 для iPhone: Tor с мостами РФ, AdBlock Premium и закрытые вкладки за Face ID.", "Personal privacy browser V 1.0 for iPhone: Tor with bridges, AdBlock Premium, and Face ID private tabs."))
                        .font(ThemePalette.uiFont(14.5))
                        .foregroundStyle(secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                        .contentTransition(.opacity)
                }

                // Smooth Sliding Language Switcher
                HStack(spacing: 4) {
                    ForEach(AppLanguage.allCases) { lang in
                        let isSelected = settings.language == lang
                        Button {
                            guard settings.language != lang else { return }
                            Haptics.selection()
                            withAnimation(.spring(response: 0.48, dampingFraction: 0.86)) {
                                settings.language = lang
                            }
                        } label: {
                            ZStack {
                                if isSelected {
                                    Capsule()
                                        .fill(isLight ? Color.white : Color.white.opacity(0.20))
                                        .shadow(color: Color.black.opacity(isLight ? 0.10 : 0.25), radius: 5, y: 2)
                                        .matchedGeometryEffect(id: "langPill", in: langNamespace)
                                }
                                Text(lang.title)
                                    .font(ThemePalette.uiFont(14, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? primary : secondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                            }
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .background(
                    Capsule()
                        .fill(isLight ? Color.black.opacity(0.06) : Color.white.opacity(0.09))
                )
                .padding(.horizontal, 20)

                // 3 Feature Pillars
                VStack(spacing: 12) {
                    featureCard(
                        symbol: "shield.lefthalf.filled",
                        colors: [Color(hex: "30B866")],
                        title: L10n.t("Tor + работа поверх VPN", "Tor + External VPN Ready"),
                        subtitle: L10n.t("Сам определяет VPN, обновляет мосты РФ, тестирует пинг и меняет маршрут при обрыве.", "Auto-detects VPN, refreshes bridges, pings endpoints, and auto-failovers on stall.")
                    )
                    featureCard(
                        symbol: "hand.raised.fill",
                        colors: [Color(hex: "E5484D")],
                        title: L10n.t("AdBlock Premium и Cookies", "AdBlock Premium & Cookies"),
                        subtitle: L10n.t("Режет баннеры, всплывающие окна, авто-редиректы и скрывает заглушки cookie.", "Blocks banners, popups, hijacks, and hides cookie consent overlays.")
                    )
                    featureCard(
                        symbol: "faceid",
                        colors: [Color(hex: "FF9500")],
                        title: L10n.t("Группы вкладок + Face ID", "Tab Groups + Face ID"),
                        subtitle: L10n.t("Отдельная закрытая группа вкладок с тегами, Drag & Drop и авто-блокировкой.", "Isolated locked tab group with inline tags, Drag & Drop, and instant auto-lock.")
                    )
                }
                .padding(.top, 4)

                Spacer(minLength: 20)
            }
            .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Step 2: Theme, Wallpapers, Font Weight & UI Scale (Live Preview!)

    private var stepAppearance: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .center, spacing: 4) {
                    Text(L10n.t("Настрой внешний вид", "Customize Your Look"))
                        .font(ThemePalette.uiFont(24, weight: .bold))
                        .foregroundStyle(primary)
                    Text(L10n.t("Все изменения сразу видны на превью", "Changes update live on the preview"))
                        .font(ThemePalette.uiFont(13))
                        .foregroundStyle(secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

                LiveThemeMiniPreview(settings: settings)

                // Theme Segmented Switcher
                Picker(L10n.t("Тема", "Theme"), selection: $settings.themeMode) {
                    ForEach(AppThemeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                // Font Weight & UI Scale Sliders
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(L10n.t("Толщина шрифта", "Font Weight"))
                                .font(ThemePalette.uiFont(13.5, weight: .medium)).foregroundStyle(primary)
                            Spacer()
                            Text(settings.uiFontWeightTitle)
                                .font(ThemePalette.uiFont(13, weight: .semibold)).foregroundStyle(ThemePalette.online)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(settings.uiFontWeightLevel) },
                                set: { settings.uiFontWeightLevel = Int($0.rounded()) }
                            ),
                            in: 0...2,
                            step: 1
                        )
                        .tint(isLight ? .black : .white)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(L10n.t("Масштаб интерфейса", "UI Text Scale"))
                                .font(ThemePalette.uiFont(13.5, weight: .medium)).foregroundStyle(primary)
                            Spacer()
                            Text("\(Int((settings.uiFontScale * 100).rounded()))%")
                                .font(ThemePalette.uiFont(13, weight: .semibold, design: .monospaced)).foregroundStyle(ThemePalette.online)
                        }
                        Slider(value: $settings.uiFontScale, in: 0.90...1.20, step: 0.05)
                            .tint(isLight ? .black : .white)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(cardBg).overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(ThemePalette.hairline(), lineWidth: 0.7)))

                // Wallpapers Carousel
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L10n.t("ОБОИ", "WALLPAPERS"))
                            .font(ThemePalette.uiFont(11.5, weight: .semibold)).foregroundStyle(secondary)
                        Spacer()
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Label(L10n.t("Из Фото", "Photos"), systemImage: "plus")
                                .font(ThemePalette.uiFont(12.5, weight: .semibold))
                                .foregroundStyle(Color(hex: "60A5FA"))
                        }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(WallpaperOption.allCases.filter { $0 != .customPhoto && $0 != .pureBlack }) { wp in
                                let active = settings.wallpaper == wp
                                Button {
                                    Haptics.selection()
                                    settings.wallpaper = wp
                                } label: {
                                    Image(wp.rawValue)
                                        .resizable().scaledToFill()
                                        .frame(width: 58, height: 102)
                                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                .strokeBorder(active ? ThemePalette.online : ThemePalette.hairline(), lineWidth: active ? 2.2 : 0.8)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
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
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    // MARK: - Step 3: Search, Tor Launch Mode, AdBlock & Face ID

    private var stepSetup: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .center, spacing: 4) {
                    Text(L10n.t("Быстрая настройка", "Quick Setup"))
                        .font(ThemePalette.uiFont(24, weight: .bold))
                        .foregroundStyle(primary)
                    Text(L10n.t("Можно изменить в любой момент в Настройках", "You can change these anytime in Settings"))
                        .font(ThemePalette.uiFont(13))
                        .foregroundStyle(secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

                // Default Search Engine
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.t("ПОИСКОВИК ПО УМОЛЧАНИЮ", "DEFAULT SEARCH ENGINE"))
                        .font(ThemePalette.uiFont(11.5, weight: .semibold)).foregroundStyle(secondary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach([SearchEngine.duckDuckGoOnion, .google, .torch, .brave]) { engine in
                            let active = settings.defaultSearchEngine == engine
                            Button {
                                Haptics.selection()
                                settings.defaultSearchEngine = engine
                            } label: {
                                HStack(spacing: 6) {
                                    if engine.isOnion {
                                        Circle().fill(ThemePalette.online).frame(width: 6, height: 6)
                                    }
                                    Text(engine.title)
                                        .font(ThemePalette.uiFont(13.5, weight: .semibold))
                                        .foregroundStyle(active ? (isLight ? .white : .black) : primary)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(active ? (isLight ? Color.black : Color.white) : cardBg)
                                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(ThemePalette.hairline(), lineWidth: 0.7))
                                )
                            }
                            .buttonStyle(LiquidPressStyle())
                        }
                    }
                }

                // Tor Startup Mode
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.t("ЗАПУСК СЕТИ TOR", "TOR STARTUP"))
                        .font(ThemePalette.uiFont(11.5, weight: .semibold)).foregroundStyle(secondary)
                    HStack(spacing: 8) {
                        torStartupChip(autoConnect: false, title: L10n.t("Вручную", "Manual"), subtitle: L10n.t("По кнопке щита", "Tap shield to connect"))
                        torStartupChip(autoConnect: true, title: L10n.t("Сразу при входе", "On Launch"), subtitle: L10n.t("Авто-подключение", "Auto-connect Tor"))
                    }
                }

                // Protection Toggles
                VStack(spacing: 12) {
                    Toggle(isOn: Binding(
                        get: { settings.adBlockMode == .premium },
                        set: { settings.adBlockMode = $0 ? .premium : .off }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("AdBlock Premium")
                                .font(ThemePalette.uiFont(15, weight: .semibold)).foregroundStyle(primary)
                            Text(L10n.t("Баннеры, попандеры и анти-редирект", "Banners, popunders, anti-redirect"))
                                .font(ThemePalette.uiFont(12)).foregroundStyle(secondary)
                        }
                    }
                    Divider().overlay(ThemePalette.hairline())
                    Toggle(isOn: Binding(
                        get: { settings.cookieBannerMode == .strict },
                        set: { settings.cookieBannerMode = $0 ? .strict : .off }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("Скрывать cookie-баннеры", "Hide Cookie Banners"))
                                .font(ThemePalette.uiFont(15, weight: .semibold)).foregroundStyle(primary)
                            Text(L10n.t("Как в Safari + заглушки 18+", "Safari-style consent & overlay hider"))
                                .font(ThemePalette.uiFont(12)).foregroundStyle(secondary)
                        }
                    }
                    Divider().overlay(ThemePalette.hairline())
                    Toggle(isOn: $settings.vaultFaceIDEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("Face ID для приватной папки", "Face ID for Private Folder"))
                                .font(ThemePalette.uiFont(15, weight: .semibold)).foregroundStyle(primary)
                            Text(L10n.t("Авто-блокировка сразу при выходе", "Auto-locks immediately on exit"))
                                .font(ThemePalette.uiFont(12)).foregroundStyle(secondary)
                        }
                    }
                }
                .padding(14)
                .tint(ThemePalette.online)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(cardBg).overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(ThemePalette.hairline(), lineWidth: 0.7)))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    private func torStartupChip(autoConnect: Bool, title: String, subtitle: String) -> some View {
        let active = settings.autoConnectTor == autoConnect
        return Button {
            Haptics.selection()
            settings.autoConnectTor = autoConnect
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(ThemePalette.uiFont(14, weight: .bold))
                    .foregroundStyle(active ? (isLight ? .white : .black) : primary)
                Text(subtitle)
                    .font(ThemePalette.uiFont(11.5))
                    .foregroundStyle(active ? (isLight ? Color.white.opacity(0.75) : Color.black.opacity(0.65)) : secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(active ? (isLight ? Color.black : Color.white) : cardBg)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(ThemePalette.hairline(), lineWidth: 0.7))
            )
        }
        .buttonStyle(LiquidPressStyle())
    }

    private func featureCard(symbol: String, colors: [Color], title: String, subtitle: String) -> some View {
        HStack(spacing: 13) {
            TelegramSquircleIcon(symbol: symbol, colors: colors, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(ThemePalette.uiFont(15, weight: .semibold))
                    .foregroundStyle(primary)
                Text(subtitle)
                    .font(ThemePalette.uiFont(12.2))
                    .foregroundStyle(secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(cardBg)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(ThemePalette.hairline(), lineWidth: 0.7))
        )
    }

    private func finishOnboarding() {
        Haptics.success()
        withAnimation(Motion.spring(reduced: settings.reducedMotionOverride)) {
            settings.hasCompletedOnboarding = true
        }
        if settings.autoConnectTor && tor.phase == .disconnected {
            tor.connect()
        }
    }
}
