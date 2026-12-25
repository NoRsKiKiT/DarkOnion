import SwiftUI

// MARK: - Exact Three-Piece Floating Liquid Glass Bottom Bar (Approved Reference Layout)

struct BottomLiquidBar: View {
    let metrics: DeviceMetrics
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @ObservedObject var settings: AppSettings
    let onVoiceTap: () -> Void
    let onOpenTorSheet: () -> Void

    @State private var capsuleDragX: CGFloat = 0
    @State private var capsuleDragY: CGFloat = 0

    private var statusDotColor: Color {
        if settings.torMode == .customSocks5 {
            return tor.phase.isConnected ? ThemePalette.online : ThemePalette.warning
        }
        switch tor.phase {
        case .connected: return ThemePalette.online
        case .connecting: return ThemePalette.warning
        case .error: return ThemePalette.danger
        case .disconnected: return tor.isExternalVPNActive ? Color(hex: "60A5FA") : Color.white.opacity(0.35)
        }
    }

    private var displayAddressText: String {
        guard let url = store.activeTab?.url else {
            return "Запрос или .onion"
        }
        return url.host?.replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression) ?? url.absoluteString
    }

    private var isOnHomePage: Bool {
        store.activeTab?.url == nil
    }

    var body: some View {
        let collapsed = store.isBarCollapsed && !isOnHomePage
        HStack(spacing: metrics.isCompact ? 9 : 11) {
            // LEFT: Circular Liquid Glass Back Button
            Button {
                Haptics.light()
                if store.canGoBack {
                    store.goBackCommand?()
                } else if !isOnHomePage {
                    store.openHomePage()
                }
            } label: {
                ZStack {
                    LiquidGlassBackground(
                        shape: Circle(),
                        tintOpacity: settings.glassOpacity,
                        interactive: true
                    )
                    Image(systemName: "chevron.left")
                        .font(.system(size: metrics.isCompact ? 17 : 19, weight: .medium))
                        .foregroundStyle(.white.opacity((store.canGoBack || !isOnHomePage) ? 0.94 : 0.40))
                }
                .frame(width: collapsed ? 38 : metrics.bottomBarButtonSize, height: collapsed ? 38 : metrics.bottomBarButtonSize)
            }
            .buttonStyle(LiquidPressStyle())
            .contextMenu {
                if store.canGoForward {
                    Button("Вперёд", systemImage: "chevron.right") { store.goForwardCommand?() }
                }
                if !isOnHomePage {
                    Button("На главную", systemImage: "house") { store.openHomePage() }
                    Button("Меню страницы", systemImage: "ellipsis.circle") { store.showPageMenu = true }
                }
                Button("История", systemImage: "clock") { store.showHistorySheet = true }
                Button("Загрузки", systemImage: "arrow.down.circle") { store.showDownloadsSheet = true }
            }

            // CENTER: Floating Liquid Glass Address & Tor Capsule
            ZStack(alignment: .bottom) {
                LiquidGlassBackground(
                    shape: Capsule(),
                    tintOpacity: settings.glassOpacity,
                    interactive: true
                )

                // Hairline live load progress inside bottom of capsule
                if store.isLoading && store.loadProgress > 0 && store.loadProgress < 1 {
                    GeometryReader { geo in
                        Capsule()
                            .fill(settings.accentPalette.color.opacity(0.85))
                            .frame(width: max(8, geo.size.width * store.loadProgress), height: 2.2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 2.2)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 1.5)
                }

                HStack(spacing: 8) {
                    // Compact Tor Shield-Onion Status Button (Tap -> Tor Control Sheet)
                    Button {
                        Haptics.light()
                        onOpenTorSheet()
                    } label: {
                        OnionShieldGlyph(statusColor: statusDotColor, size: collapsed ? 18 : 21)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(LiquidPressStyle())
                    .accessibilityLabel("Управление Tor")

                    // Address / Search Trigger
                    Button {
                        Haptics.selection()
                        store.addressInput = store.activeTab?.urlString ?? ""
                        withAnimation(Motion.spring(reduced: settings.reducedMotionOverride)) {
                            store.isEditingAddress = true
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(displayAddressText)
                                .font(.system(size: collapsed ? 13.5 : (metrics.isCompact ? 15 : 16), weight: isOnHomePage ? .regular : .medium))
                                .foregroundStyle(isOnHomePage ? ThemePalette.secondaryText(highContrast: settings.highContrastText) : .white)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    // Right Action inside Capsule: Mic on home page, Stop/Reload or Menu on web page
                    if isOnHomePage {
                        Button {
                            Haptics.light()
                            onVoiceTap()
                        } label: {
                            Image(systemName: "mic")
                                .font(.system(size: metrics.isCompact ? 16 : 17.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.86))
                                .frame(width: 30, height: 30)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(LiquidPressStyle())
                        .accessibilityLabel("Голосовой поиск")
                    } else if store.isLoading {
                        Button {
                            Haptics.light()
                            store.stopCommand?()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(LiquidPressStyle())
                    } else {
                        Button {
                            Haptics.light()
                            store.showPageMenu = true
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.88))
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(LiquidPressStyle())
                        .contextMenu {
                            Button("Обновить", systemImage: "arrow.clockwise") { store.reloadCommand?() }
                            Button("Найти на странице", systemImage: "text.magnifyingglass") {
                                withAnimation(Motion.snappy()) { store.showFindInPage = true }
                            }
                            Button("Режим чтения OLED", systemImage: "doc.plaintext") {
                                store.extractReaderCommand? { title, blocks in
                                    store.readerTitle = title
                                    store.readerBlocks = blocks
                                    store.showReaderMode = true
                                }
                            }
                            Button("В папку «\(settings.effectiveVaultName)»", systemImage: "lock.fill") {
                                store.sendActiveTabToVault()
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(height: collapsed ? 38 : metrics.bottomBarCapsuleHeight)
            .offset(x: capsuleDragX * 0.25, y: min(0, capsuleDragY * 0.2))
            .simultaneousGesture(
                DragGesture(minimumDistance: 22)
                    .onChanged { value in
                        guard settings.swipeBarSwitchesTabs else { return }
                        capsuleDragX = value.translation.width
                        capsuleDragY = value.translation.height
                    }
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        withAnimation(Motion.spring(reduced: settings.reducedMotionOverride)) {
                            capsuleDragX = 0
                            capsuleDragY = 0
                        }
                        if dy < -52 && abs(dy) > abs(dx) {
                            Haptics.medium()
                            store.showTabsOverview = true
                        } else if settings.swipeBarSwitchesTabs && abs(dx) > 58 && abs(dx) > abs(dy) {
                            store.switchTabByOffset(dx < 0 ? 1 : -1)
                        }
                    }
            )

            // RIGHT: Circular Liquid Glass Tabs Button
            Button {
                Haptics.medium()
                store.showTabsOverview = true
            } label: {
                ZStack {
                    LiquidGlassBackground(
                        shape: Circle(),
                        tintOpacity: settings.glassOpacity,
                        interactive: true
                    )
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "square.on.square")
                            .font(.system(size: collapsed ? 16 : (metrics.isCompact ? 17 : 18.5), weight: .medium))
                            .foregroundStyle(.white.opacity(0.94))
                        if store.visibleBadgeCount > 1 && !collapsed {
                            Text("\(min(99, store.visibleBadgeCount))")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.white))
                                .offset(x: 9, y: -7)
                        }
                    }
                }
                .frame(width: collapsed ? 38 : metrics.bottomBarButtonSize, height: collapsed ? 38 : metrics.bottomBarButtonSize)
            }
            .buttonStyle(LiquidPressStyle())
            .contextMenu {
                Button("Новая вкладка", systemImage: "plus") { store.newTab(scope: .regular) }
                Button("Вкладка инкогнито", systemImage: "eyeglasses") { store.newTab(scope: .incognito) }
                Button("Папка «\(settings.effectiveVaultName)»", systemImage: "lock.fill") {
                    store.activeScope = .vault
                    store.showTabsOverview = true
                }
                Divider()
                Button("Закрыть текущую", systemImage: "xmark", role: .destructive) {
                    if let current = store.activeTab { store.closeTab(current) }
                }
            }
            .accessibilityLabel("Вкладки")
        }
        .padding(.horizontal, metrics.horizontalPadding)
        .padding(.bottom, metrics.bottomBarPaddingBottom)
        .animation(Motion.spring(reduced: settings.reducedMotionOverride), value: collapsed)
    }
}

struct LiquidPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1.0)
            .opacity(configuration.isPressed ? 0.82 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}
