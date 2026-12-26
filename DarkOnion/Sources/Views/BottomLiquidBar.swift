import SwiftUI

struct BottomLiquidBar: View {
    let metrics: DeviceMetrics
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @ObservedObject var settings: AppSettings
    let onVoiceTap: () -> Void
    let onOpenTorSheet: () -> Void

    @State private var capsuleDragX: CGFloat = 0
    @State private var capsuleDragY: CGFloat = 0

    private var isLight: Bool { settings.themeMode == .light }
    private var iconTint: Color { isLight ? Color(hex: "1C1C1E") : .white }

    private var statusDotColor: Color {
        if settings.torMode == .customSocks5 {
            return tor.phase.isConnected ? ThemePalette.online : ThemePalette.warning
        }
        switch tor.phase {
        case .connected: return ThemePalette.online
        case .connecting: return ThemePalette.warning
        case .error: return ThemePalette.danger
        case .disconnected: return tor.isExternalVPNActive ? Color(hex: "60A5FA") : iconTint.opacity(0.35)
        }
    }

    private var displayAddressText: String {
        guard let url = store.activeTab?.url else {
            return L10n.t("Запрос или .onion", "Search or .onion")
        }
        return url.host?.replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression) ?? url.absoluteString
    }

    private var isOnHomePage: Bool { store.activeTab?.url == nil }

    var body: some View {
        let collapsed = store.isBarCollapsed && !isOnHomePage
        HStack(spacing: metrics.isCompact ? 9 : 11) {
            // LEFT: Back Button
            Button {
                Haptics.light()
                if store.canGoBack { store.goBackCommand?() }
                else if !isOnHomePage { store.openHomePage() }
            } label: {
                ZStack {
                    LiquidGlassBackground(shape: Circle(), tintOpacity: settings.glassOpacity, interactive: true)
                    Image(systemName: "chevron.left")
                        .font(.system(size: metrics.isCompact ? 17 : 19, weight: .medium))
                        .foregroundStyle(iconTint.opacity((store.canGoBack || !isOnHomePage) ? 0.94 : 0.35))
                }
                .frame(width: collapsed ? 38 : metrics.bottomBarButtonSize, height: collapsed ? 38 : metrics.bottomBarButtonSize)
            }
            .buttonStyle(LiquidPressStyle())
            .contextMenu {
                if store.canGoForward { Button(L10n.t("Вперёд", "Forward"), systemImage: "chevron.right") { store.goForwardCommand?() } }
                if !isOnHomePage {
                    Button(L10n.t("На главную", "Home"), systemImage: "house") { store.openHomePage() }
                    Button(L10n.t("Настройки сайта", "Site Settings"), systemImage: "slider.horizontal.3") { store.showPerSiteSheet = true }
                }
                Button(L10n.t("Оффлайн-архив", "Offline Archive"), systemImage: "tray.full") { store.showOfflineArchive = true }
                Button(L10n.t("История", "History"), systemImage: "clock") { store.showHistorySheet = true }
                Button(L10n.t("Загрузки", "Downloads"), systemImage: "arrow.down.circle") { store.showDownloadsSheet = true }
            }

            // CENTER: Floating Address & Tor Capsule (Swipe L/R tabs, Up overview, Down tab search!)
            ZStack(alignment: .bottom) {
                LiquidGlassBackground(shape: Capsule(), tintOpacity: settings.glassOpacity, interactive: true)

                if store.isLoading && store.loadProgress > 0 && store.loadProgress < 1 {
                    GeometryReader { geo in
                        Capsule()
                            .fill(settings.accentPalette.color.opacity(0.9))
                            .frame(width: max(8, geo.size.width * store.loadProgress), height: 2.2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 2.2)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 1.5)
                }

                HStack(spacing: 8) {
                    Button {
                        Haptics.light()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            store.showShieldMenu.toggle()
                        }
                    } label: {
                        OnionShieldGlyph(statusColor: statusDotColor, size: collapsed ? 18 : 21, isLight: isLight, pulsing: tor.phase.isConnecting)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(LiquidPressStyle())
                    .contextMenu {
                        Button(tor.phase.isConnected ? L10n.t("Выключить Tor", "Disconnect Tor") : L10n.t("Включить Tor", "Connect Tor"),
                               systemImage: "power") {
                            tor.toggleConnection()
                        }
                        Button(L10n.t("Управление Tor", "Tor Control"), systemImage: "slider.horizontal.3") { onOpenTorSheet() }
                        Button(L10n.t("Мосты и пинг", "Bridges & Ping"), systemImage: "antenna.radiowaves.left.and.right") { store.showBridgesSheet = true }
                    }

                    Button {
                        Haptics.selection()
                        store.addressInput = store.activeTab?.urlString ?? ""
                        withAnimation(Motion.spring(reduced: settings.reducedMotionOverride)) {
                            store.isEditingAddress = true
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(displayAddressText)
                                .font(ThemePalette.uiFont(collapsed ? 13.5 : (metrics.isCompact ? 15 : 16), weight: isOnHomePage ? .regular : .medium))
                                .foregroundStyle(isOnHomePage ? ThemePalette.secondaryText(highContrast: settings.highContrastText) : iconTint)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if isOnHomePage {
                        Button { Haptics.light(); onVoiceTap() } label: {
                            Image(systemName: "mic").font(.system(size: metrics.isCompact ? 16 : 17.5, weight: .medium)).foregroundStyle(iconTint.opacity(0.86)).frame(width: 30, height: 30)
                        }
                        .buttonStyle(LiquidPressStyle())
                    } else if store.isLoading {
                        Button { Haptics.light(); store.stopCommand?() } label: {
                            Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(iconTint.opacity(0.85)).frame(width: 30, height: 30)
                        }
                        .buttonStyle(LiquidPressStyle())
                    } else {
                        Button { Haptics.light(); store.showPageMenu = true } label: {
                            Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).foregroundStyle(iconTint.opacity(0.88)).frame(width: 30, height: 30)
                        }
                        .buttonStyle(LiquidPressStyle())
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(height: collapsed ? 38 : metrics.bottomBarCapsuleHeight)
            .offset(x: capsuleDragX * 0.25, y: capsuleDragY * 0.16)
            .simultaneousGesture(
                DragGesture(minimumDistance: 22)
                    .onChanged { v in
                        guard settings.swipeBarSwitchesTabs else { return }
                        capsuleDragX = v.translation.width; capsuleDragY = v.translation.height
                    }
                    .onEnded { v in
                        let dx = v.translation.width, dy = v.translation.height
                        withAnimation(Motion.spring(reduced: settings.reducedMotionOverride)) { capsuleDragX = 0; capsuleDragY = 0 }
                        if dy < -52 && abs(dy) > abs(dx) {
                            Haptics.medium(); store.showTabsOverview = true
                        } else if dy > 48 && abs(dy) > abs(dx) {
                            Haptics.light(); store.showTabSearch = true
                        } else if settings.swipeBarSwitchesTabs && abs(dx) > 58 && abs(dx) > abs(dy) {
                            store.switchTabByOffset(dx < 0 ? 1 : -1)
                        }
                    }
            )

            // RIGHT: Tabs Button (clean Safari circle, no count badge)
            Button {
                Haptics.medium(); store.showTabsOverview = true
            } label: {
                ZStack {
                    LiquidGlassBackground(shape: Circle(), tintOpacity: settings.glassOpacity, interactive: true)
                    Image(systemName: "square.on.square")
                        .font(.system(size: collapsed ? 16 : (metrics.isCompact ? 17 : 18.5), weight: .medium))
                        .foregroundStyle(iconTint.opacity(0.94))
                }
                .frame(width: collapsed ? 38 : metrics.bottomBarButtonSize, height: collapsed ? 38 : metrics.bottomBarButtonSize)
            }
            .buttonStyle(LiquidPressStyle())
            .contextMenu {
                Button(L10n.t("Новая вкладка", "New Tab"), systemImage: "plus") { store.newTab(scope: .regular) }
                Button(L10n.t("Поиск вкладок", "Search Tabs"), systemImage: "magnifyingglass") { store.showTabSearch = true }
                Button(L10n.t("Инкогнито", "Incognito"), systemImage: "eyeglasses") { store.newTab(scope: .incognito) }
                Button(settings.neutralVaultLabel, systemImage: "lock.fill") {
                    store.showTabsOverview = true
                }
            }
        }
        .padding(.horizontal, metrics.horizontalPadding)
        .padding(.bottom, metrics.bottomBarPaddingBottom)
        .animation(Motion.spring(reduced: settings.reducedMotionOverride), value: collapsed)
    }
}

struct LiquidPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .opacity(configuration.isPressed ? 0.84 : 1.0)
            .animation(.spring(response: 0.16, dampingFraction: 0.78), value: configuration.isPressed)
    }
}
