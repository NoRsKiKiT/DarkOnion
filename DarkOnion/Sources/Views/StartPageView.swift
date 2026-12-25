import SwiftUI

struct StartPageView: View {
    let metrics: DeviceMetrics
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @ObservedObject var settings: AppSettings
    let onOpenTorSheet: () -> Void

    @State private var appearAnimated = false

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: metrics.favoriteSpacing), count: metrics.favoriteColumns)
    }

    private var statusColor: Color {
        switch tor.phase {
        case .connected: return ThemePalette.online
        case .connecting: return ThemePalette.warning
        case .error: return ThemePalette.danger
        case .disconnected: return tor.isExternalVPNActive ? Color(hex: "60A5FA") : Color.white.opacity(0.42)
        }
    }

    private var reportPrimaryText: String {
        switch tor.phase {
        case .connected:
            return tor.currentLatencyMs > 0 ? "\(tor.currentLatencyMs) мс" : "Активен"
        case .connecting(let progress, _):
            return "\(progress)%"
        case .error:
            return "Ошибка"
        case .disconnected:
            return tor.isExternalVPNActive ? "VPN готов" : "Оффлайн"
        }
    }

    private var reportSubtitleText: String {
        let trackers = settings.totalBlockedTrackers
        switch tor.phase {
        case .connected:
            return "\(tor.activeTransportLabel) • Трекеры: \(trackers)"
        case .connecting(_, let summary):
            return summary
        case .error:
            return "Нажмите для настройки мостов"
        case .disconnected:
            return tor.isExternalVPNActive
                ? "Нажмите, чтобы включить Tor поверх VPN"
                : "Нажмите для запуска Tor • Трекеры: \(trackers)"
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: metrics.isCompact ? 24 : 30) {
                // Header: DarkOnion + circular liquid-glass Settings button
                HStack(alignment: .center) {
                    Text("DarkOnion")
                        .font(.system(size: metrics.titleFontSize, weight: .bold, design: .default))
                        .foregroundStyle(ThemePalette.primaryText(highContrast: settings.highContrastText))
                        .tracking(-0.6)

                    Spacer()

                    Button {
                        Haptics.light()
                        store.showSettings = true
                    } label: {
                        ZStack {
                            LiquidGlassBackground(
                                shape: Circle(),
                                tintOpacity: settings.glassOpacity * 0.85,
                                interactive: true,
                                specularStrength: 0.9
                            )
                            Image(systemName: "gearshape")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        .frame(width: 40, height: 40)
                    }
                    .buttonStyle(LiquidPressStyle())
                    .contextMenu {
                        Button("Управление Tor", systemImage: "shield.lefthalf.filled") {
                            onOpenTorSheet()
                        }
                        Button("Новая цепочка", systemImage: "arrow.triangle.2.circlepath") {
                            tor.requestNewCircuit()
                            store.showToast("Обновляем цепочку Tor…", symbol: "arrow.triangle.2.circlepath", style: .info)
                        }
                        Button("Мосты и тест пинга", systemImage: "point.3.connected.trianglepath.dotted") {
                            store.showBridgesSheet = true
                        }
                        Divider()
                        Button("Загрузки", systemImage: "arrow.down.circle") {
                            store.showDownloadsSheet = true
                        }
                        Button("История", systemImage: "clock") {
                            store.showHistorySheet = true
                        }
                    }
                    .accessibilityLabel("Настройки")
                }
                .padding(.top, metrics.isCompact ? 10 : 18)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    guard settings.doubleTapPanicAction else { return }
                    Haptics.warning()
                    tor.requestNewCircuit()
                    store.showToast("Быстрая смена личности Tor", symbol: "flame.fill", style: .warning)
                }

                // Section 1: Избранное (4-column borderless Safari grid with Telegram-style squircles)
                VStack(alignment: .leading, spacing: 16) {
                    Button {
                        Haptics.selection()
                        store.showBookmarksSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Text("Избранное")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(ThemePalette.primaryText(highContrast: settings.highContrastText))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText).opacity(0.65))
                                .offset(y: 1)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    LazyVGrid(columns: gridColumns, spacing: 20) {
                        ForEach(Array(store.favorites.enumerated()), id: \.element.id) { index, fav in
                            Button {
                                Haptics.light()
                                store.openInput(fav.urlString, inNewTab: false)
                            } label: {
                                VStack(spacing: 8) {
                                    FavoriteBrandIcon(item: fav, size: metrics.favoriteIconSize)
                                    Text(fav.title)
                                        .font(.system(size: metrics.isCompact ? 11.5 : 12.2, weight: .medium))
                                        .foregroundStyle(ThemePalette.primaryText(highContrast: settings.highContrastText).opacity(0.92))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LiquidPressStyle())
                            .opacity(appearAnimated ? 1 : 0)
                            .offset(y: appearAnimated ? 0 : 12)
                            .animation(
                                settings.reducedMotionOverride
                                    ? .none
                                    : .spring(response: 0.42, dampingFraction: 0.84).delay(Double(min(index, 8)) * 0.03),
                                value: appearAnimated
                            )
                            .contextMenu {
                                Button("Открыть", systemImage: "safari") {
                                    store.openInput(fav.urlString)
                                }
                                Button("В новой вкладке", systemImage: "plus.square.on.square") {
                                    store.openInput(fav.urlString, inNewTab: true)
                                }
                                Button("В папку «\(settings.effectiveVaultName)»", systemImage: "lock.fill") {
                                    if let url = fav.url { store.moveTabToVault(url, title: fav.title) }
                                }
                                Divider()
                                Button("Изменить", systemImage: "pencil") {
                                    store.editingFavorite = fav
                                    store.showAddFavoriteSheet = true
                                }
                                Button("Скопировать ссылку", systemImage: "doc.on.doc") {
                                    UIPasteboard.general.string = fav.urlString
                                    store.showToast("Ссылка скопирована", symbol: "doc.on.doc.fill", style: .info)
                                }
                                Button("Удалить", systemImage: "trash", role: .destructive) {
                                    store.deleteFavorite(fav)
                                }
                            }
                        }

                        // + Добавить tile (clean frosted glass squircle matching approved mockup)
                        Button {
                            Haptics.light()
                            store.editingFavorite = nil
                            store.showAddFavoriteSheet = true
                        } label: {
                            VStack(spacing: 8) {
                                ZStack {
                                    LiquidGlassBackground(
                                        shape: RoundedRectangle(cornerRadius: metrics.favoriteIconSize * 0.245, style: .continuous),
                                        tintOpacity: settings.glassOpacity * 0.72,
                                        interactive: true,
                                        specularStrength: 0.75
                                    )
                                    Image(systemName: "plus")
                                        .font(.system(size: metrics.favoriteIconSize * 0.36, weight: .light))
                                        .foregroundStyle(.white.opacity(0.88))
                                }
                                .frame(width: metrics.favoriteIconSize, height: metrics.favoriteIconSize)

                                Text("Добавить")
                                    .font(.system(size: metrics.isCompact ? 11.5 : 12.2, weight: .medium))
                                    .foregroundStyle(ThemePalette.primaryText(highContrast: settings.highContrastText).opacity(0.86))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LiquidPressStyle())
                    }
                }

                // Section 2: Отчёт Tor (tapping opens full Tor Control Sheet!)
                if settings.showTorReportCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Button {
                            Haptics.medium()
                            onOpenTorSheet()
                        } label: {
                            HStack(spacing: 5) {
                                Text("Отчёт Tor")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(ThemePalette.primaryText(highContrast: settings.highContrastText))
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText).opacity(0.65))
                                    .offset(y: 1)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            Haptics.medium()
                            onOpenTorSheet()
                        } label: {
                            HStack(spacing: 14) {
                                OnionShieldGlyph(statusColor: statusColor, size: 28)
                                    .frame(width: 38, height: 38)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(reportPrimaryText)
                                        .font(.system(size: 18, weight: .bold, design: .rounded))
                                        .foregroundStyle(ThemePalette.primaryText(highContrast: settings.highContrastText))
                                        .contentTransition(.numericText())
                                    Text(reportSubtitleText)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText))
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 8)

                                LatencySparkline(
                                    samples: tor.latencySamples,
                                    strokeColor: tor.phase.isConnected ? Color.white.opacity(0.78) : Color.white.opacity(0.32)
                                )
                                .frame(width: metrics.isCompact ? 56 : 74, height: 28)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.40))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 16)
                            .background {
                                LiquidGlassBackground(
                                    shape: RoundedRectangle(cornerRadius: 20, style: .continuous),
                                    tintOpacity: settings.glassOpacity * 0.92,
                                    interactive: true,
                                    specularStrength: 0.92
                                )
                            }
                        }
                        .buttonStyle(LiquidPressStyle())
                        .contextMenu {
                            Button(tor.phase.isConnected ? "Отключить Tor" : "Подключить Tor", systemImage: "power") {
                                tor.toggleConnection()
                            }
                            Button("Новая цепочка", systemImage: "arrow.triangle.2.circlepath") {
                                tor.requestNewCircuit()
                            }
                            Button("Мосты и тест пинга", systemImage: "speedometer") {
                                store.showBridgesSheet = true
                            }
                            if tor.isExternalVPNActive {
                                Button("Режим поверх VPN", systemImage: "shield.lefthalf.filled") {
                                    settings.torMode = .vpnDirect
                                    tor.connect()
                                }
                            }
                        }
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
                store.showToast("Цепочка и пинг обновлены", symbol: "checkmark.circle.fill", style: .success)
            } else {
                tor.connect()
            }
        }
        .onAppear {
            withAnimation {
                appearAnimated = true
            }
        }
    }
}
