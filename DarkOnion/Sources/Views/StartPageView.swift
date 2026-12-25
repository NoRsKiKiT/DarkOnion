import SwiftUI

struct StartPageView: View {
    let metrics: DeviceMetrics
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @ObservedObject var settings: AppSettings
    let onOpenTorSheet: () -> Void

    @State private var appearAnimated = false

    private var isLight: Bool { settings.themeMode == .light }
    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: metrics.favoriteSpacing), count: metrics.favoriteColumns)
    }

    private var statusColor: Color {
        switch tor.phase {
        case .connected: return ThemePalette.online
        case .connecting: return ThemePalette.warning
        case .error: return ThemePalette.danger
        case .disconnected: return tor.isExternalVPNActive ? Color(hex: "60A5FA") : (isLight ? Color.black.opacity(0.35) : Color.white.opacity(0.42))
        }
    }

    private var reportPrimaryText: String {
        switch tor.phase {
        case .connected:
            return tor.currentLatencyMs > 0 ? "\(tor.currentLatencyMs) мс" : L10n.t("Активен", "Active")
        case .connecting(let progress, _): return "\(progress)%"
        case .error: return L10n.t("Ошибка", "Error")
        case .disconnected:
            return tor.isExternalVPNActive ? L10n.t("VPN готов", "VPN Ready") : L10n.t("Оффлайн", "Offline")
        }
    }

    private var reportSubtitleText: String {
        let trackers = settings.totalBlockedTrackers + settings.totalBlockedRedirects
        switch tor.phase {
        case .connected:
            return "\(tor.activeTransportLabel) • \(L10n.t("Защита", "Blocked")): \(trackers)"
        case .connecting(_, let summary): return summary
        case .error: return L10n.t("Нажмите для настройки мостов", "Tap to configure bridges")
        case .disconnected:
            return tor.isExternalVPNActive
                ? L10n.t("Нажмите, чтобы включить Tor поверх VPN", "Tap to start Tor over VPN")
                : "\(L10n.t("Нажмите для Tor • Блок:", "Tap for Tor • Blocked:")) \(trackers)"
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: metrics.isCompact ? 24 : 30) {
                HStack(alignment: .center) {
                    Text(settings.effectiveDisguiseLabel)
                        .font(ThemePalette.uiFont(metrics.titleFontSize, weight: .bold))
                        .foregroundStyle(ThemePalette.primaryText(highContrast: settings.highContrastText))
                        .tracking(-0.6)

                    Spacer()

                    HStack(spacing: 10) {
                        // One-tap iOS Tor On/Off button (long-press opens Tor Control panel)
                        Button {
                            Haptics.medium()
                            tor.toggleConnection()
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(tor.phase.isConnected
                                          ? Color(hex: "30B866")
                                          : (isLight ? Color.white.opacity(0.78) : Color(hex: "1C1C20").opacity(0.88)))
                                    .overlay(
                                        Circle().strokeBorder(
                                            tor.phase.isConnected
                                                ? Color(hex: "30B866")
                                                : (isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.14)),
                                            lineWidth: 0.75
                                        )
                                    )
                                if case .connecting(let progress, _) = tor.phase {
                                    Circle()
                                        .trim(from: 0, to: CGFloat(max(0.1, Double(progress) / 100.0)))
                                        .stroke(Color(hex: "FF9500"), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                        .padding(2)
                                        .animation(.easeOut(duration: 0.3), value: progress)
                                }
                                Image(systemName: "power")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(
                                        tor.phase.isConnected
                                            ? Color.white
                                            : (tor.phase.isConnecting ? Color(hex: "FF9500") : ThemePalette.primaryText(highContrast: true).opacity(0.88))
                                    )
                            }
                            .frame(width: 40, height: 40)
                        }
                        .buttonStyle(LiquidPressStyle())
                        .accessibilityLabel(tor.phase.isConnected ? L10n.t("Выключить Tor", "Disconnect Tor") : L10n.t("Включить Tor", "Connect Tor"))
                        .contextMenu {
                            Button(L10n.t("Управление Tor (Авто / Мосты)", "Tor Control (Auto / Bridges)"), systemImage: "slider.horizontal.3") { onOpenTorSheet() }
                            Button(L10n.t("Мосты и пинг", "Bridges & Ping"), systemImage: "antenna.radiowaves.left.and.right") { store.showBridgesSheet = true }
                            if tor.phase.isConnected {
                                Button(L10n.t("Новая цепочка", "New Circuit"), systemImage: "arrow.triangle.2.circlepath") { tor.requestNewCircuit() }
                            }
                        }

                        Button {
                            Haptics.light(); store.showSettings = true
                        } label: {
                            ZStack {
                                LiquidGlassBackground(shape: Circle(), tintOpacity: settings.glassOpacity * 0.85, interactive: true, specularStrength: 0.9)
                                Image(systemName: "gearshape")
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundStyle(ThemePalette.primaryText(highContrast: true).opacity(0.9))
                            }
                            .frame(width: 40, height: 40)
                        }
                        .buttonStyle(LiquidPressStyle())
                        .contextMenu {
                            Button(L10n.t("Управление Tor", "Tor Control"), systemImage: "shield.lefthalf.filled") { onOpenTorSheet() }
                            Button(L10n.t("Новая цепочка", "New Circuit"), systemImage: "arrow.triangle.2.circlepath") { tor.requestNewCircuit() }
                            Button(L10n.t("Оффлайн-архив", "Offline Archive"), systemImage: "tray.full") { store.showOfflineArchive = true }
                            Button(L10n.t("Мосты и пинг", "Bridges & Ping"), systemImage: "antenna.radiowaves.left.and.right") { store.showBridgesSheet = true }
                        }
                    }
                }
                .padding(.top, metrics.isCompact ? 10 : 18)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    guard settings.doubleTapPanicAction else { return }
                    store.triggerPanicAction()
                }

                // Избранное (4-column borderless Safari grid)
                VStack(alignment: .leading, spacing: 16) {
                    Button { Haptics.selection(); store.showBookmarksSheet = true } label: {
                        HStack(spacing: 5) {
                            Text(L10n.t("Избранное", "Favorites"))
                                .font(ThemePalette.uiFont(20, weight: .bold))
                                .foregroundStyle(ThemePalette.primaryText(highContrast: settings.highContrastText))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText).opacity(0.65))
                                .offset(y: 1)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)

                    LazyVGrid(columns: gridColumns, spacing: 20) {
                        ForEach(Array(store.favorites.enumerated()), id: \.element.id) { index, fav in
                            Button {
                                Haptics.light(); store.openInput(fav.urlString, inNewTab: false)
                            } label: {
                                VStack(spacing: 8) {
                                    FavoriteBrandIcon(item: fav, size: metrics.favoriteIconSize)
                                    Text(fav.title)
                                        .font(ThemePalette.uiFont(metrics.isCompact ? 11.2 : 12.0, weight: .medium))
                                        .foregroundStyle(ThemePalette.primaryText(highContrast: settings.highContrastText).opacity(0.92))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.78)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LiquidPressStyle())
                            .opacity(appearAnimated ? 1 : 0)
                            .offset(y: appearAnimated ? 0 : 12)
                            .animation(settings.reducedMotionOverride ? .none : .spring(response: 0.42, dampingFraction: 0.84).delay(Double(min(index, 8)) * 0.03), value: appearAnimated)
                            .contextMenu {
                                Button(L10n.t("Открыть", "Open"), systemImage: "safari") { store.openInput(fav.urlString) }
                                Button(L10n.t("В новой вкладке", "New Tab"), systemImage: "plus.square.on.square") { store.openInput(fav.urlString, inNewTab: true) }
                                Button(L10n.t("В приватную папку", "Send to Private Folder"), systemImage: "lock.fill") {
                                    if let url = fav.url { store.moveTabToVault(url, title: fav.title) }
                                }
                                Divider()
                                Button(L10n.t("Изменить", "Edit"), systemImage: "pencil") { store.editingFavorite = fav; store.showAddFavoriteSheet = true }
                                Button(L10n.t("Удалить", "Delete"), systemImage: "trash", role: .destructive) { store.deleteFavorite(fav) }
                            }
                        }

                        Button {
                            Haptics.light(); store.editingFavorite = nil; store.showAddFavoriteSheet = true
                        } label: {
                            VStack(spacing: 8) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: metrics.favoriteIconSize * 0.23, style: .continuous)
                                        .fill(settings.themeMode == .light ? Color(hex: "E8E8ED") : (settings.themeMode == .dark ? Color(hex: "1E1E24") : Color(hex: "111113")))
                                    RoundedRectangle(cornerRadius: metrics.favoriteIconSize * 0.23, style: .continuous)
                                        .strokeBorder(isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.10), lineWidth: 0.6)
                                    Image(systemName: "plus")
                                        .font(.system(size: metrics.favoriteIconSize * 0.34, weight: .regular))
                                        .foregroundStyle(isLight ? Color(hex: "3A3A3C") : (settings.themeMode == .dark ? Color(hex: "AEAEB2") : Color(hex: "8E8E93")))
                                }
                                .frame(width: metrics.favoriteIconSize, height: metrics.favoriteIconSize)
                                Text(L10n.t("Добавить", "Add"))
                                    .font(ThemePalette.uiFont(metrics.isCompact ? 11.5 : 12.2, weight: .medium))
                                    .foregroundStyle(ThemePalette.primaryText(highContrast: settings.highContrastText).opacity(0.86))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LiquidPressStyle())
                    }
                }

                // Отчёт Tor (no Недавно закрытые!)
                if settings.showTorReportCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Button { Haptics.medium(); onOpenTorSheet() } label: {
                            HStack(spacing: 5) {
                                Text(L10n.t("Отчёт Tor", "Tor Report"))
                                    .font(ThemePalette.uiFont(20, weight: .bold))
                                    .foregroundStyle(ThemePalette.primaryText(highContrast: settings.highContrastText))
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText).opacity(0.65))
                                    .offset(y: 1)
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)

                        Button { Haptics.medium(); onOpenTorSheet() } label: {
                            HStack(spacing: 14) {
                                OnionShieldGlyph(statusColor: statusColor, size: 28, isLight: isLight, pulsing: tor.phase.isConnecting || tor.phase.isConnected)
                                    .frame(width: 38, height: 38)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(reportPrimaryText)
                                        .font(ThemePalette.uiFont(18, weight: .bold, design: .rounded))
                                        .foregroundStyle(ThemePalette.primaryText(highContrast: settings.highContrastText))
                                        .contentTransition(.numericText())
                                    Text(reportSubtitleText)
                                        .font(ThemePalette.uiFont(12.5, weight: .medium))
                                        .foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText))
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                LatencySparkline(
                                    samples: tor.latencySamples,
                                    strokeColor: tor.phase.isConnected ? ThemePalette.primaryText(highContrast: true).opacity(0.78) : ThemePalette.primaryText(highContrast: true).opacity(0.32)
                                )
                                .frame(width: metrics.isCompact ? 56 : 74, height: 28)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true).opacity(0.5))
                            }
                            .padding(.horizontal, 16).padding(.vertical, 16)
                            .background {
                                LiquidGlassBackground(shape: RoundedRectangle(cornerRadius: 20, style: .continuous), tintOpacity: settings.glassOpacity * 0.92, interactive: true, specularStrength: 0.92)
                            }
                        }
                        .buttonStyle(LiquidPressStyle())
                    }
                }

                Spacer(minLength: 106)
            }
            .padding(.horizontal, metrics.horizontalPadding)
            .frame(maxWidth: metrics.isPad ? 760 : .infinity)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            if tor.phase.isConnected {
                tor.requestNewCircuit()
                await tor.measureLocalTorRTT()
                store.showToast(L10n.t("Цепочка обновлена", "Circuit refreshed"), symbol: "checkmark.circle.fill", style: .success)
            } else {
                tor.connect()
            }
        }
        .onAppear { withAnimation { appearAnimated = true } }
    }
}
