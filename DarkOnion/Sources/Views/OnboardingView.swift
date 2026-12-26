import SwiftUI
import PhotosUI

struct OnboardingView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var tor: TorManager
    @ObservedObject var browser: BrowserStore

    private let totalSteps = 5
    @State private var step: Int = 0
    @State private var movingForward: Bool = true
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var heroPulse: Bool = false

    private var isLight: Bool { settings.themeMode == .light }
    private var primary: Color { ThemePalette.primaryText(highContrast: true) }
    private var secondary: Color { ThemePalette.secondaryText(highContrast: true) }
    private var cardBg: Color { ThemePalette.surface(mode: settings.themeMode) }
    private var accent: Color { settings.accentPalette.color }

    private var slideTransition: AnyTransition {
        let insertionEdge: Edge = movingForward ? .trailing : .leading
        let removalEdge: Edge = movingForward ? .leading : .trailing
        return .asymmetric(
            insertion: .move(edge: insertionEdge).combined(with: .opacity),
            removal: .move(edge: removalEdge).combined(with: .opacity)
        )
    }

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let isShort = h < 700
            let isCompactH = h < 790
            let contentMaxW: CGFloat = geo.size.width >= 700 ? 520 : .infinity

            VStack(spacing: 0) {
                // Tappable Progress Bar + Skip
                HStack(spacing: 12) {
                    HStack(spacing: 6) {
                        ForEach(0..<totalSteps, id: \.self) { idx in
                            Button {
                                guard idx != step else { return }
                                Haptics.selection()
                                go(to: idx)
                            } label: {
                                Capsule()
                                    .fill(idx == step ? (isLight ? Color.black : Color.white) : (idx < step ? accent.opacity(0.85) : primary.opacity(0.20)))
                                    .frame(width: idx == step ? 26 : 8, height: 7)
                                    .padding(.vertical, 6)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer()
                    if step < totalSteps - 1 {
                        Button(L10n.t("Пропустить", "Skip")) {
                            finishOnboarding()
                        }
                        .font(ThemePalette.uiFont(13.5, weight: .medium))
                        .foregroundStyle(secondary)
                    } else {
                        Text("\(step + 1) / \(totalSteps)")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(secondary)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, isShort ? 6 : 12)
                .frame(maxWidth: contentMaxW)

                // Non-scrolling fixed-viewport step container with smooth back-and-forth transitions
                ZStack {
                    Group {
                        switch step {
                        case 0:
                            stepWelcome(isShort: isShort, isCompactH: isCompactH)
                        case 1:
                            stepTorAndVPN(isShort: isShort, isCompactH: isCompactH)
                        case 2:
                            stepCapabilities(isShort: isShort, isCompactH: isCompactH)
                        case 3:
                            stepAppearance(isShort: isShort, isCompactH: isCompactH)
                        default:
                            stepReady(isShort: isShort, isCompactH: isCompactH)
                        }
                    }
                    .id(step)
                    .transition(slideTransition)
                }
                .frame(maxWidth: contentMaxW, maxHeight: .infinity)
                .clipped()

                // Bottom Navigation Action Bar
                HStack(spacing: 12) {
                    if step > 0 {
                        Button {
                            Haptics.light()
                            go(to: step - 1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(primary)
                                .frame(width: isShort ? 46 : 52, height: isShort ? 46 : 52)
                                .background(LiquidGlassBackground(shape: Circle(), tintOpacity: settings.glassOpacity, interactive: true))
                        }
                        .buttonStyle(LiquidPressStyle())
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                    }

                    Button {
                        Haptics.medium()
                        if step < totalSteps - 1 {
                            go(to: step + 1)
                        } else {
                            finishOnboarding()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Text(step < totalSteps - 1
                                 ? L10n.t("Далее", "Continue")
                                 : L10n.t("Начать пользоваться", "Start Browsing"))
                                .font(ThemePalette.uiFont(isShort ? 15 : 16, weight: .bold))
                            Image(systemName: step < totalSteps - 1 ? "arrow.right" : "checkmark")
                                .font(.system(size: 14, weight: .bold))
                        }
                        .foregroundStyle(isLight ? .white : .black)
                        .frame(maxWidth: .infinity)
                        .frame(height: isShort ? 46 : 52)
                        .background(Capsule().fill(isLight ? Color.black : Color.white))
                    }
                    .buttonStyle(LiquidPressStyle())
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, isShort ? 10 : 16)
                .frame(maxWidth: contentMaxW)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background { WallpaperBackdrop(settings: settings) }
        .preferredColorScheme(ThemePalette.colorScheme)
        .onAppear {
            tor.refreshVPNStatus()
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                heroPulse = true
            }
        }
    }

    private func go(to target: Int) {
        let clamped = max(0, min(totalSteps - 1, target))
        movingForward = clamped >= step
        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.36)) {
            step = clamped
        }
    }

    // MARK: - Slide 1: Welcome & Language

    private func stepWelcome(isShort: Bool, isCompactH: Bool) -> some View {
        VStack(spacing: isShort ? 12 : (isCompactH ? 16 : 20)) {
            Spacer(minLength: 4)

            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [ThemePalette.online.opacity(heroPulse ? 0.30 : 0.16), .clear], center: .center, startRadius: 6, endRadius: isShort ? 54 : 74))
                    .frame(width: isShort ? 86 : 118, height: isShort ? 86 : 118)
                OnionShieldGlyph(statusColor: ThemePalette.online, size: isShort ? 46 : 60, isLight: isLight, pulsing: true)
            }

            VStack(spacing: 6) {
                Text(L10n.t("DarkOnion V 1.0", "DarkOnion V 1.0"))
                    .font(ThemePalette.uiFont(isShort ? 25 : 29, weight: .bold))
                    .foregroundStyle(primary)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.85)
                Text(L10n.t(
                    "Личный приватный браузер для iPhone: Tor с мостами РФ, AdBlock Premium, видео без ограничений и вкладки за Face ID.",
                    "Personal privacy browser for iPhone: Tor with bridges, AdBlock Premium, direct video downloads, and Face ID tabs."
                ))
                .font(ThemePalette.uiFont(isShort ? 12.8 : 14))
                .foregroundStyle(secondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.88)
                .padding(.horizontal, 6)
            }

            // Silky-smooth zero-jitter sliding language switcher
            GeometryReader { barGeo in
                let langs = AppLanguage.allCases
                let segW = (barGeo.size.width - 8) / CGFloat(max(1, langs.count))
                let activeIdx = langs.firstIndex(of: settings.language) ?? 0
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(isLight ? Color.white : Color.white.opacity(0.22))
                        .shadow(color: Color.black.opacity(isLight ? 0.10 : 0.25), radius: 5, y: 2)
                        .frame(width: max(0, segW), height: isShort ? 34 : 38)
                        .offset(x: CGFloat(activeIdx) * segW)
                        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: settings.language)

                    HStack(spacing: 0) {
                        ForEach(langs) { lang in
                            let isSelected = settings.language == lang
                            Button {
                                guard settings.language != lang else { return }
                                Haptics.selection()
                                withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                                    settings.language = lang
                                }
                            } label: {
                                Text(lang.title)
                                    .font(ThemePalette.uiFont(13.5, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? primary : secondary)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(4)
            }
            .frame(height: isShort ? 42 : 46)
            .background(Capsule().fill(isLight ? Color.black.opacity(0.06) : Color.white.opacity(0.10)))
            .padding(.horizontal, 28)

            // 4 Concise Pillars
            VStack(spacing: isShort ? 7 : 10) {
                compactFeatureCard(
                    symbol: "shield.lefthalf.filled", color: Color(hex: "30B866"),
                    title: L10n.t("Встроенный Tor + мосты РФ", "Built-in Tor + Bridges"),
                    subtitle: L10n.t("Авто-выбор маршрута, VPN и обход блокировок.", "Smart routing, VPN support, auto-failover."),
                    isShort: isShort
                )
                compactFeatureCard(
                    symbol: "hand.raised.fill", color: Color(hex: "E5484D"),
                    title: L10n.t("AdBlock Premium и Cookies", "AdBlock Premium & Cookies"),
                    subtitle: L10n.t("Режет рекламу, попапы, редиректы и заглушки.", "Stops ads, popups, redirects, consent walls."),
                    isShort: isShort
                )
                compactFeatureCard(
                    symbol: "arrow.down.circle.fill", color: Color(hex: "0A84FF"),
                    title: L10n.t("Видео и фото в оригинале", "Original Video & Photo Saves"),
                    subtitle: L10n.t("Загрузка из плеера и перевод текста с картинок.", "In-player download + Live Text image translate."),
                    isShort: isShort
                )
                compactFeatureCard(
                    symbol: "faceid", color: Color(hex: "FF9500"),
                    title: L10n.t("Приватная папка + Пароли", "Private Folder + Vault"),
                    subtitle: L10n.t("Изоляция вкладок и AES-256 пароли за Face ID.", "Auto-locking tab group and encrypted logins."),
                    isShort: isShort
                )
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Slide 2: Tor Network, Live VPN Detection & Shield

    private func stepTorAndVPN(isShort: Bool, isCompactH: Bool) -> some View {
        VStack(spacing: isShort ? 10 : (isCompactH ? 14 : 18)) {
            Spacer(minLength: 2)

            slideHeader(
                title: L10n.t("Сеть Tor и защита", "Tor Network & Shield"),
                subtitle: L10n.t("Три слоя шифрования и умный выбор маршрута", "Three encrypted hops with smart route selection"),
                isShort: isShort
            )

            // Visual 3-hop diagram + Live VPN status
            VStack(spacing: isShort ? 8 : 12) {
                HStack(spacing: 4) {
                    hopNode(icon: "iphone", label: "iPhone", tint: primary)
                    hopArrow()
                    hopNode(icon: "shield.fill", label: L10n.t("Вход", "Guard"), tint: Color(hex: "0A84FF"))
                    hopArrow()
                    hopNode(icon: "point.3.connected.trianglepath.dotted", label: L10n.t("Узел", "Relay"), tint: Color(hex: "9B51E0"))
                    hopArrow()
                    hopNode(icon: "globe", label: ".onion", tint: ThemePalette.online)
                }

                Divider().overlay(ThemePalette.hairline())

                HStack(spacing: 8) {
                    Circle()
                        .fill(tor.isExternalVPNActive ? ThemePalette.online : secondary.opacity(0.45))
                        .frame(width: 8, height: 8)
                    Text(tor.isExternalVPNActive
                         ? L10n.t("Внешний VPN обнаружен", "External VPN detected")
                         : L10n.t("Внешний VPN не активен", "No external VPN active"))
                        .font(ThemePalette.uiFont(isShort ? 12 : 12.8, weight: .semibold))
                        .foregroundStyle(primary)
                    Spacer()
                    Text(tor.isExternalVPNActive
                         ? (tor.detectedVPNInterface.isEmpty ? "VPN + Tor" : tor.detectedVPNInterface)
                         : L10n.t("Мосты РФ", "Bridges"))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(tor.isExternalVPNActive ? ThemePalette.online : accent)
                }
            }
            .padding(isShort ? 11 : 14)
            .background(cardSurface)

            // Tor mode summary pills
            HStack(spacing: 6) {
                ForEach(TorMode.allCases) { mode in
                    let active = settings.torMode == mode
                    Button {
                        Haptics.selection()
                        settings.torMode = mode
                    } label: {
                        Text(mode.shortLabel)
                            .font(ThemePalette.uiFont(isShort ? 10.8 : 11.5, weight: .semibold))
                            .foregroundStyle(active ? (isLight ? .white : .black) : primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, isShort ? 7 : 8.5)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(active ? (isLight ? Color.black : Color.white) : cardBg)
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(ThemePalette.hairline(), lineWidth: 0.7))
                            )
                    }
                    .buttonStyle(LiquidPressStyle())
                }
            }

            // Tor Startup Selector
            HStack(spacing: 8) {
                torStartupChip(
                    autoConnect: false,
                    title: L10n.t("Вручную", "Manual"),
                    subtitle: L10n.t("Через щит снизу", "Tap bottom shield"),
                    isShort: isShort
                )
                torStartupChip(
                    autoConnect: true,
                    title: L10n.t("Сразу при входе", "On Launch"),
                    subtitle: L10n.t("Автоподключение", "Auto-connect Tor"),
                    isShort: isShort
                )
            }

            // AdBlock & Cookies toggles
            VStack(spacing: isShort ? 8 : 11) {
                Toggle(isOn: Binding(
                    get: { settings.adBlockMode == .premium },
                    set: { settings.adBlockMode = $0 ? .premium : .off }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("AdBlock Premium")
                            .font(ThemePalette.uiFont(isShort ? 13.5 : 14.5, weight: .semibold)).foregroundStyle(primary)
                        Text(L10n.t("Блокировка рекламы, баннеров и редиректов", "Blocks ads, banners & redirect hijacks"))
                            .font(ThemePalette.uiFont(isShort ? 11 : 11.8)).foregroundStyle(secondary).lineLimit(1)
                    }
                }
                Divider().overlay(ThemePalette.hairline())
                Toggle(isOn: Binding(
                    get: { settings.cookieBannerMode == .strict },
                    set: { settings.cookieBannerMode = $0 ? .strict : .off }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.t("Скрывать cookie-баннеры", "Hide Cookie Banners"))
                            .font(ThemePalette.uiFont(isShort ? 13.5 : 14.5, weight: .semibold)).foregroundStyle(primary)
                        Text(L10n.t("Как в Safari + скрытие окон 18+", "Safari-style consent & overlay hider"))
                            .font(ThemePalette.uiFont(isShort ? 11 : 11.8)).foregroundStyle(secondary).lineLimit(1)
                    }
                }
            }
            .padding(isShort ? 11 : 14)
            .tint(ThemePalette.online)
            .background(cardSurface)

            Spacer(minLength: 2)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Slide 3: Standout Capabilities

    private func stepCapabilities(isShort: Bool, isCompactH: Bool) -> some View {
        VStack(spacing: isShort ? 10 : (isCompactH ? 14 : 18)) {
            Spacer(minLength: 2)

            slideHeader(
                title: L10n.t("Всё под рукой", "Built for Daily Use"),
                subtitle: L10n.t("Инструменты, которых нет в обычном браузере", "Power tools designed for Safari-smooth speed"),
                isShort: isShort
            )

            VStack(spacing: isShort ? 8 : 11) {
                capabilityRow(
                    symbol: "play.rectangle.fill", color: Color(hex: "0A84FF"),
                    title: L10n.t("Скачивание видео отовсюду", "Download Video Anywhere"),
                    subtitle: L10n.t("Кнопка ↓ прямо в плеере в исходном качестве, выбор разрешения и ручной скан всех потоков страницы.", "In-player ↓ button in original quality, resolution picker, and full-page stream scanner."),
                    isShort: isShort
                )
                capabilityRow(
                    symbol: "text.viewfinder", color: Color(hex: "32ADE6"),
                    title: L10n.t("Фото и Live-перевод на картинке", "Photos & Live Image Translation"),
                    subtitle: L10n.t("Быстрое удержание (0.25с): сохранить в Фото в оригинале или перевести текст прямо поверх картинки.", "Fast 0.25s hold: save full-res image to Photos or translate comic/page text inline."),
                    isShort: isShort
                )
                capabilityRow(
                    symbol: "book.pages.fill", color: Color(hex: "9B51E0"),
                    title: L10n.t("Режим комиксов и вкладки с тегами", "Comic Reader & Tagged Tabs"),
                    subtitle: L10n.t("Свайпы в обе стороны закрывают вкладку, лента без отступов, тап по краям экрана и теги над ссылками.", "Smooth two-way swipe close, seamless strip mode, edge tap scroll, and tab tags."),
                    isShort: isShort
                )
                capabilityRow(
                    symbol: "key.fill", color: Color(hex: "FF9500"),
                    title: L10n.t("Пароли AES-256 и оффлайн-архив", "AES-256 Passwords & Archive"),
                    subtitle: L10n.t("Автозаполнение за Face ID, сохранение сайтов целиком и проверка обновлений прямо из GitHub.", "Face ID autofill, offline full-page archives, and GitHub release checker."),
                    isShort: isShort
                )
            }

            HStack(spacing: 8) {
                Image(systemName: "hand.tap.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(accent)
                Text(L10n.t("Совет: нажмите на щит слева снизу, чтобы быстро управлять Tor и защитой", "Tip: tap the bottom-left shield for quick Tor & protection controls"))
                    .font(ThemePalette.uiFont(isShort ? 11.2 : 12, weight: .medium))
                    .foregroundStyle(secondary)
                    .lineLimit(2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, isShort ? 7 : 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(cardBg.opacity(0.85)))

            Spacer(minLength: 2)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Slide 4: Appearance (Live Preview, ZERO vertical scroll!)

    private func stepAppearance(isShort: Bool, isCompactH: Bool) -> some View {
        let previewScale: CGFloat = isShort ? 0.68 : (isCompactH ? 0.86 : 1.0)
        let previewH: CGFloat = 214 * previewScale

        return VStack(spacing: isShort ? 8 : (isCompactH ? 11 : 14)) {
            Spacer(minLength: 2)

            slideHeader(
                title: L10n.t("Твой стиль и обои", "Style & Wallpapers"),
                subtitle: L10n.t("Меняй тему, акцент и шрифт — превью живое", "Live preview updates as you customize"),
                isShort: isShort
            )

            LiveThemeMiniPreview(settings: settings)
                .scaleEffect(previewScale)
                .frame(height: previewH)

            Picker(L10n.t("Тема", "Theme"), selection: $settings.themeMode) {
                ForEach(AppThemeMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            // Compact 8-swatch accent row
            HStack(spacing: 0) {
                ForEach(AppAccentPalette.allCases) { pal in
                    let active = settings.accentPalette == pal
                    Button {
                        Haptics.selection()
                        withAnimation(.easeInOut(duration: 0.2)) { settings.accentPalette = pal }
                    } label: {
                        Circle()
                            .fill(pal.color)
                            .frame(width: isShort ? 23 : 27, height: isShort ? 23 : 27)
                            .overlay(
                                Circle()
                                    .strokeBorder(active ? primary : Color.clear, lineWidth: 2)
                                    .padding(-3)
                            )
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Compact side-by-side Font Weight & Scale Card
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(L10n.t("Шрифт", "Weight")).font(ThemePalette.uiFont(11.5, weight: .medium)).foregroundStyle(secondary)
                        Spacer()
                        Text(settings.uiFontWeightTitle).font(ThemePalette.uiFont(11, weight: .semibold)).foregroundStyle(accent).lineLimit(1)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(settings.uiFontWeightLevel) },
                            set: { settings.uiFontWeightLevel = Int($0.rounded()) }
                        ),
                        in: 0...2,
                        step: 1
                    )
                    .tint(accent)
                }

                Divider().frame(height: 36).overlay(ThemePalette.hairline())

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(L10n.t("Масштаб", "Scale")).font(ThemePalette.uiFont(11.5, weight: .medium)).foregroundStyle(secondary)
                        Spacer()
                        Text("\(Int((settings.uiFontScale * 100).rounded()))%").font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(accent)
                    }
                    Slider(value: $settings.uiFontScale, in: 0.90...1.20, step: 0.05)
                        .tint(accent)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, isShort ? 7 : 10)
            .background(cardSurface)

            // Horizontal wallpaper strip (horizontal scroll only!)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.t("ОБОИ", "WALLPAPERS"))
                        .font(ThemePalette.uiFont(10.8, weight: .semibold)).foregroundStyle(secondary)
                    Spacer()
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        Label(L10n.t("Из Фото", "Photos"), systemImage: "plus")
                            .font(ThemePalette.uiFont(12, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(WallpaperOption.allCases.filter { $0 != .customPhoto && $0 != .pureBlack }) { wp in
                            let active = settings.wallpaper == wp
                            Button {
                                Haptics.selection()
                                settings.wallpaper = wp
                            } label: {
                                Image(wp.rawValue)
                                    .resizable().scaledToFill()
                                    .frame(width: isShort ? 46 : 54, height: isShort ? 68 : 84)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .strokeBorder(active ? accent : ThemePalette.hairline(), lineWidth: active ? 2.2 : 0.8)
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

            Spacer(minLength: 2)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Slide 5: Search Engine, Privacy Defaults & Ready Summary

    private func stepReady(isShort: Bool, isCompactH: Bool) -> some View {
        VStack(spacing: isShort ? 10 : (isCompactH ? 14 : 18)) {
            Spacer(minLength: 2)

            slideHeader(
                title: L10n.t("Поиск и готовность", "Search & Final Touch"),
                subtitle: L10n.t("Всё можно поменять позже в Настройках", "Everything stays editable in Settings"),
                isShort: isShort
            )

            // Search Engine 2x2 Grid
            VStack(alignment: .leading, spacing: 7) {
                Text(L10n.t("ПОИСКОВИК ПО УМОЛЧАНИЮ", "DEFAULT SEARCH ENGINE"))
                    .font(ThemePalette.uiFont(10.8, weight: .semibold)).foregroundStyle(secondary)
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
                                    .font(ThemePalette.uiFont(isShort ? 12.8 : 13.5, weight: .semibold))
                                    .foregroundStyle(active ? (isLight ? .white : .black) : primary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12).padding(.vertical, isShort ? 8 : 10)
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

            // 3 Quick Privacy Toggles
            VStack(spacing: isShort ? 8 : 11) {
                Toggle(isOn: $settings.vaultFaceIDEnabled) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.t("Face ID для приватной папки", "Face ID for Private Folder"))
                            .font(ThemePalette.uiFont(isShort ? 13.5 : 14.5, weight: .semibold)).foregroundStyle(primary)
                        Text(L10n.t("Авто-блокировка сразу при выходе", "Locks automatically on exit"))
                            .font(ThemePalette.uiFont(isShort ? 11 : 11.8)).foregroundStyle(secondary).lineLimit(1)
                    }
                }
                Divider().overlay(ThemePalette.hairline())
                Toggle(isOn: $settings.appSwitcherPrivacyBlur) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.t("Скрывать экран в списке приложений", "Blur in App Switcher"))
                            .font(ThemePalette.uiFont(isShort ? 13.5 : 14.5, weight: .semibold)).foregroundStyle(primary)
                        Text(L10n.t("Чёрный экран с логотипом при сворачивании", "Covers preview when backgrounded"))
                            .font(ThemePalette.uiFont(isShort ? 11 : 11.8)).foregroundStyle(secondary).lineLimit(1)
                    }
                }
                Divider().overlay(ThemePalette.hairline())
                Toggle(isOn: $settings.panicShakeEnabled) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.t("Жест паники встряхиванием", "Shake Panic Gesture"))
                            .font(ThemePalette.uiFont(isShort ? 13.5 : 14.5, weight: .semibold)).foregroundStyle(primary)
                        Text(L10n.t("Мгновенно прячет вкладки и блокирует папку", "Hides tabs and locks vault instantly"))
                            .font(ThemePalette.uiFont(isShort ? 11 : 11.8)).foregroundStyle(secondary).lineLimit(1)
                    }
                }
            }
            .padding(isShort ? 11 : 14)
            .tint(ThemePalette.online)
            .background(cardSurface)

            // Setup Summary Card
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(ThemePalette.online)
                    Text(L10n.t("Твоя конфигурация готова", "Your setup is ready"))
                        .font(ThemePalette.uiFont(isShort ? 12.8 : 13.5, weight: .semibold))
                        .foregroundStyle(primary)
                }
                HStack(spacing: 6) {
                    summaryPill(settings.themeMode.title)
                    summaryPill(settings.defaultSearchEngine.title)
                    summaryPill(settings.autoConnectTor ? L10n.t("Авто-Tor", "Auto Tor") : L10n.t("Tor вручную", "Manual Tor"))
                    summaryPill(settings.adBlockMode == .premium ? "AdBlock" : L10n.t("Без AdBlock", "No AdBlock"))
                }
            }
            .padding(isShort ? 10 : 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardSurface)

            Spacer(minLength: 2)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Helpers

    private var cardSurface: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(cardBg)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(ThemePalette.hairline(), lineWidth: 0.7))
    }

    private func slideHeader(title: String, subtitle: String, isShort: Bool) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(ThemePalette.uiFont(isShort ? 21 : 25, weight: .bold))
                .foregroundStyle(primary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.85)
            Text(subtitle)
                .font(ThemePalette.uiFont(isShort ? 12 : 13.2))
                .foregroundStyle(secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity)
    }

    private func hopNode(icon: String, label: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(Circle().fill(tint.opacity(0.14)))
            Text(label)
                .font(ThemePalette.uiFont(10.2, weight: .semibold))
                .foregroundStyle(primary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private func hopArrow() -> some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(secondary.opacity(0.55))
            .padding(.bottom, 14)
    }

    private func summaryPill(_ text: String) -> some View {
        Text(text)
            .font(ThemePalette.uiFont(10.5, weight: .semibold))
            .foregroundStyle(primary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(isLight ? Color.black.opacity(0.06) : Color.white.opacity(0.10)))
    }

    private func torStartupChip(autoConnect: Bool, title: String, subtitle: String, isShort: Bool) -> some View {
        let active = settings.autoConnectTor == autoConnect
        return Button {
            Haptics.selection()
            settings.autoConnectTor = autoConnect
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(ThemePalette.uiFont(isShort ? 13 : 13.8, weight: .bold))
                    .foregroundStyle(active ? (isLight ? .white : .black) : primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(ThemePalette.uiFont(isShort ? 10.6 : 11.4))
                    .foregroundStyle(active ? (isLight ? Color.white.opacity(0.75) : Color.black.opacity(0.65)) : secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(isShort ? 10 : 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(active ? (isLight ? Color.black : Color.white) : cardBg)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(ThemePalette.hairline(), lineWidth: 0.7))
            )
        }
        .buttonStyle(LiquidPressStyle())
    }

    private func compactFeatureCard(symbol: String, color: Color, title: String, subtitle: String, isShort: Bool) -> some View {
        HStack(spacing: 11) {
            TelegramSquircleIcon(symbol: symbol, colors: [color], size: isShort ? 30 : 35)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(ThemePalette.uiFont(isShort ? 13.2 : 14.5, weight: .semibold))
                    .foregroundStyle(primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(ThemePalette.uiFont(isShort ? 11.2 : 12))
                    .foregroundStyle(secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, isShort ? 10 : 13)
        .padding(.vertical, isShort ? 7.5 : 10.5)
        .background(cardSurface)
    }

    private func capabilityRow(symbol: String, color: Color, title: String, subtitle: String, isShort: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            TelegramSquircleIcon(symbol: symbol, colors: [color], size: isShort ? 32 : 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(ThemePalette.uiFont(isShort ? 13.5 : 14.8, weight: .semibold))
                    .foregroundStyle(primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(ThemePalette.uiFont(isShort ? 11.2 : 12.2))
                    .foregroundStyle(secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.84)
            }
            Spacer(minLength: 0)
        }
        .padding(isShort ? 10 : 13)
        .background(cardSurface)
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
