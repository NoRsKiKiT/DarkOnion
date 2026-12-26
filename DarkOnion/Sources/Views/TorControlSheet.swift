import SwiftUI

struct TorControlSheet: View {
    @ObservedObject var tor: TorManager
    @ObservedObject var bridgeStore: BridgeStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var browser: BrowserStore
    @Environment(\.dismiss) private var dismiss

    @State private var showLogs = false
    @State private var showSocksEditor = false
    @State private var isRotatingCircuit = false
    @State private var orbitSpin = false
    @State private var haloPulse = false
    @State private var selectedHopID: String?

    private var isLight: Bool { settings.themeMode == .light }
    private var bg: Color { ThemePalette.background(mode: settings.themeMode) }
    private var cardBg: Color { ThemePalette.surface(mode: settings.themeMode) }
    private var textPrimary: Color { ThemePalette.primaryText(highContrast: settings.highContrastText) }
    private var textSecondary: Color { ThemePalette.secondaryText(highContrast: settings.highContrastText) }

    private var statusAccent: Color {
        switch tor.phase {
        case .connected: return Color(hex: "22C55E")
        case .connecting: return Color(hex: "F59E0B")
        case .error: return Color(hex: "EF4444")
        case .disconnected: return tor.isExternalVPNActive ? Color(hex: "3B82F6") : Color(hex: "7C5CFF")
        }
    }

    private var statusHeadline: String {
        switch tor.phase {
        case .connected:
            return tor.isUsingSnowflake
                ? L10n.t("Защищено • Snowflake", "Protected • Snowflake")
                : L10n.t("Защищено через Tor", "Protected via Tor")
        case .connecting(let p, _):
            return L10n.t("Подключение \(p)%", "Connecting \(p)%")
        case .error:
            return L10n.t("Сбой подключения", "Connection Error")
        case .disconnected:
            return tor.isExternalVPNActive
                ? L10n.t("VPN обнаружен", "VPN Ready")
                : L10n.t("Tor выключен", "Tor Disconnected")
        }
    }

    private var statusSubtitle: String {
        switch tor.phase {
        case .connected:
            return "\(tor.activeTransportLabel) • \(tor.currentNetworkKind.title)"
        case .connecting(_, let summary):
            return summary
        case .error(let msg):
            return msg
        case .disconnected:
            return tor.isExternalVPNActive
                ? L10n.t("Нажмите кольцо для запуска поверх \(tor.detectedVPNInterface)", "Tap the ring to launch over \(tor.detectedVPNInterface)")
                : L10n.t("Нажмите кольцо для защищённого запуска", "Tap the ring to start Tor")
        }
    }

    private var currentCountryOption: TorCountryOption {
        TorCountryOption.presets.first(where: { $0.code == settings.exitCountryCode.lowercased() })
            ?? TorCountryOption(code: "", name: L10n.t("Авто", "Auto"), flag: "🌐")
    }

    private var bestBridgeLatencyText: String {
        let online = bridgeStore.bridges.compactMap { $0.lastStatus == .online ? $0.latencyMs : nil }.min()
        if let online { return L10n.t("\(online) мс", "\(online) ms") }
        return L10n.t("Не проверено", "Untested")
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    heroConnectionStage
                    if tor.phase.isConnected || !tor.circuitHops.isEmpty {
                        routeVisualizerCard
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    }
                    transportModeGrid
                    if showSocksEditor || settings.torMode == .customSocks5 {
                        customSocksCard
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    quickActionsGrid
                    bridgesPortalCard
                    consoleLogCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .background(bg.ignoresSafeArea())
            .navigationTitle(L10n.t("Tor и маршрут", "Tor & Route"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Haptics.light()
                        tor.refreshVPNStatus()
                        tor.syncTorLogFile()
                        Task { await tor.measureLocalTorRTT() }
                        tor.refreshCircuits()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(textPrimary.opacity(0.85))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(settings.accentPalette.color)
                }
            }
            .onAppear {
                showSocksEditor = (settings.torMode == .customSocks5)
                tor.syncTorLogFile()
                if case .error = tor.phase { showLogs = true }
                syncAnimations()
            }
            .onChange(of: tor.phase) { _, newPhase in
                if case .error = newPhase {
                    tor.syncTorLogFile()
                    withAnimation(Motion.snappy()) { showLogs = true }
                }
                syncAnimations()
            }
            .onChange(of: settings.torMode) { _, mode in
                withAnimation(Motion.snappy()) {
                    showSocksEditor = (mode == .customSocks5)
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }

    private func syncAnimations() {
        guard !settings.reducedMotionOverride else {
            orbitSpin = false
            haloPulse = false
            return
        }
        if tor.phase.isConnecting {
            withAnimation(.linear(duration: 5.5).repeatForever(autoreverses: false)) {
                orbitSpin = true
            }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                haloPulse = true
            }
        } else if tor.phase.isConnected {
            withAnimation(.easeOut(duration: 0.3)) {
                orbitSpin = false
            }
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                haloPulse = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.3)) {
                orbitSpin = false
                haloPulse = false
            }
        }
    }

    // MARK: - 1. Bespoke Hero Orbital Connection Stage

    private var heroConnectionStage: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let progressValue: CGFloat = {
            if tor.phase.isConnected { return 1.0 }
            if case .connecting(let p, _) = tor.phase { return CGFloat(max(0.06, Double(p) / 100.0)) }
            return 0.0
        }()

        return VStack(spacing: 18) {
            // Top compact status pill + VPN indicator
            HStack {
                HStack(spacing: 6) {
                    Circle().fill(statusAccent).frame(width: 7, height: 7)
                    Text(tor.phase.isConnected ? "ONION ROUTE" : (tor.phase.isConnecting ? "BOOTSTRAPPING" : "STANDBY"))
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(statusAccent)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(statusAccent.opacity(isLight ? 0.12 : 0.18)))

                Spacer()

                HStack(spacing: 5) {
                    Image(systemName: tor.isExternalVPNActive ? "checkmark.shield.fill" : (tor.currentNetworkKind == .wifi ? "wifi" : "antenna.radiowaves.left.and.right"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tor.isExternalVPNActive ? Color(hex: "22C55E") : textSecondary)
                    Text(tor.isExternalVPNActive ? "VPN • \(tor.detectedVPNInterface)" : tor.currentNetworkKind.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tor.isExternalVPNActive ? Color(hex: "22C55E") : textSecondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(isLight ? Color.black.opacity(0.05) : Color.white.opacity(0.07)))
            }

            // Center Orbital Power Ring Button
            Button {
                Haptics.medium()
                tor.toggleConnection()
            } label: {
                ZStack {
                    // Breathing ambient halo
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [statusAccent.opacity(haloPulse ? 0.34 : 0.14), .clear],
                                center: .center,
                                startRadius: 24,
                                endRadius: 88
                            )
                        )
                        .frame(width: 170, height: 170)
                        .scaleEffect(haloPulse ? 1.07 : 0.96)

                    // Outer dashed orbital ring
                    Circle()
                        .stroke(
                            statusAccent.opacity(isLight ? 0.22 : 0.28),
                            style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [4, 7])
                        )
                        .frame(width: 126, height: 126)
                        .rotationEffect(.degrees(orbitSpin ? 360 : 0))

                    // Track circle
                    Circle()
                        .stroke(isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.10), lineWidth: 6.5)
                        .frame(width: 106, height: 106)

                    // Progress arc
                    Circle()
                        .trim(from: 0, to: progressValue)
                        .stroke(
                            AngularGradient(
                                colors: [statusAccent.opacity(0.65), statusAccent, .white.opacity(tor.phase.isConnected ? 0.9 : 0.4), statusAccent],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 6.5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: 106, height: 106)
                        .animation(settings.reducedMotionOverride ? nil : .spring(response: 0.45, dampingFraction: 0.82), value: progressValue)

                    // Inner core tactile button
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: tor.phase.isConnected
                                    ? [Color(hex: "22C55E"), Color(hex: "15803D")]
                                    : (tor.phase.isConnecting
                                       ? [Color(hex: "F59E0B"), Color(hex: "B45309")]
                                       : (isLight ? [Color(hex: "FFFFFF"), Color(hex: "EEF0F4")] : [Color(hex: "26262E"), Color(hex: "141419")])),
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 84, height: 84)
                        .overlay(
                            Circle().strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(isLight ? 0.85 : 0.28), .black.opacity(0.18)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.9
                            )
                        )
                        .shadow(color: statusAccent.opacity(tor.phase == .disconnected ? 0.16 : 0.42), radius: 16, y: 6)

                    VStack(spacing: 2) {
                        Image(systemName: tor.phase.isConnecting ? "stop.fill" : "power")
                            .font(.system(size: tor.phase.isConnecting ? 22 : 28, weight: .semibold))
                            .foregroundStyle((tor.phase == .disconnected && isLight) ? Color(hex: "1C1C1E") : .white)
                        if case .connecting(let p, _) = tor.phase {
                            Text("\(p)%")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.92))
                                .contentTransition(.numericText())
                        }
                    }
                }
                .frame(height: 146)
            }
            .buttonStyle(LiquidPressStyle())
            .accessibilityLabel(tor.phase.isConnected ? L10n.t("Выключить Tor", "Disconnect Tor") : L10n.t("Подключить Tor", "Connect Tor"))

            // Status headline + subtitle
            VStack(spacing: 4) {
                Text(statusHeadline)
                    .font(ThemePalette.uiFont(21, weight: .bold))
                    .foregroundStyle(textPrimary)
                    .contentTransition(.numericText())
                Text(statusSubtitle)
                    .font(ThemePalette.uiFont(13))
                    .foregroundStyle(textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            // Live 3-metric telemetry strip
            HStack(spacing: 0) {
                telemetryCell(
                    label: L10n.t("ПИНГ", "PING"),
                    value: tor.currentLatencyMs > 0 ? L10n.t("\(tor.currentLatencyMs) мс", "\(tor.currentLatencyMs) ms") : "—",
                    accent: tor.currentLatencyMs > 0 && tor.currentLatencyMs < 180 ? Color(hex: "22C55E") : textPrimary
                )
                Divider().frame(height: 28).opacity(0.35)
                telemetryCell(
                    label: L10n.t("СКОРОСТЬ", "SPEED"),
                    value: tor.lastSpeedTest?.formattedSpeed ?? "—",
                    accent: textPrimary
                )
                Divider().frame(height: 28).opacity(0.35)
                telemetryCell(
                    label: L10n.t("ПОРТ", "SOCKS5"),
                    value: tor.socksPort > 0 ? ":\(tor.socksPort)" : "—",
                    accent: tor.socksPort > 0 ? statusAccent : textSecondary
                )
            }
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isLight ? Color.black.opacity(0.035) : Color.white.opacity(0.045))
            )
        }
        .padding(18)
        .background {
            ZStack {
                shape.fill(cardBg)
                shape.fill(
                    RadialGradient(
                        colors: [statusAccent.opacity(isLight ? 0.14 : 0.22), .clear],
                        center: .top,
                        startRadius: 10,
                        endRadius: 240
                    )
                )
                shape.strokeBorder(
                    LinearGradient(
                        colors: [statusAccent.opacity(0.36), isLight ? Color.black.opacity(0.06) : Color.white.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            }
        }
        .clipShape(shape)
        .animation(Motion.spring(reduced: settings.reducedMotionOverride), value: tor.phase)
    }

    private func telemetryCell(label: String, value: String, accent: Color) -> some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(textSecondary)
                .tracking(0.6)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 2. Interactive 3-Hop Encrypted Route Visualizer

    private var routeVisualizerCard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 7) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(hex: "22C55E"))
                    Text(L10n.t("Цепочка шифрования", "Encrypted Route"))
                        .font(ThemePalette.uiFont(15, weight: .semibold))
                        .foregroundStyle(textPrimary)
                }
                Spacer()
                Button {
                    Haptics.light()
                    isRotatingCircuit = true
                    tor.requestNewCircuit { _ in isRotatingCircuit = false }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11.5, weight: .bold))
                            .rotationEffect(.degrees(isRotatingCircuit ? 360 : 0))
                            .animation(isRotatingCircuit ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default, value: isRotatingCircuit)
                        Text(L10n.t("Сменить IP", "New IP"))
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(Color(hex: "0A84FF"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color(hex: "0A84FF").opacity(isLight ? 0.12 : 0.18)))
                }
                .buttonStyle(LiquidPressStyle())
            }

            if tor.circuitHops.isEmpty {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("Строим 3-слойный маршрут через Tor…", "Building 3-hop Tor circuit…"))
                        .font(ThemePalette.uiFont(12.5))
                        .foregroundStyle(textSecondary)
                }
                .padding(.vertical, 4)
            } else {
                // Visual connected route strip
                HStack(spacing: 0) {
                    routeEndpointNode(icon: "iphone", label: L10n.t("Вы", "You"), tint: Color(hex: "0A84FF"))
                    ForEach(tor.circuitHops) { hop in
                        routeConnector
                        Button {
                            Haptics.selection()
                            withAnimation(Motion.snappy()) {
                                selectedHopID = (selectedHopID == hop.id) ? nil : hop.id
                            }
                        } label: {
                            VStack(spacing: 4) {
                                Text(hop.flagEmoji)
                                    .font(.system(size: 20))
                                    .frame(width: 40, height: 40)
                                    .background(
                                        Circle()
                                            .fill(selectedHopID == hop.id ? statusAccent.opacity(0.24) : (isLight ? Color.black.opacity(0.05) : Color.white.opacity(0.07)))
                                    )
                                    .overlay(
                                        Circle()
                                            .strokeBorder(selectedHopID == hop.id ? statusAccent : Color.clear, lineWidth: 1.6)
                                    )
                                Text(hop.role)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(selectedHopID == hop.id ? statusAccent : textSecondary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(LiquidPressStyle())
                    }
                    routeConnector
                    routeEndpointNode(icon: "lock.fill", label: ".onion", tint: Color(hex: "22C55E"))
                }

                // Selected hop detail strip OR exit check line
                if let activeHop = tor.circuitHops.first(where: { $0.id == selectedHopID }) ?? tor.circuitHops.last {
                    HStack(spacing: 10) {
                        Text(activeHop.flagEmoji).font(.system(size: 20))
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("\(activeHop.role) • \(activeHop.nickname)")
                                .font(ThemePalette.uiFont(13.5, weight: .semibold))
                                .foregroundStyle(textPrimary)
                            Text("\(activeHop.countryName) • \(activeHop.ip)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(textSecondary)
                        }
                        Spacer()
                        if !tor.torExitCheckStatus.isEmpty {
                            Text(tor.torExitCheckStatus.hasPrefix("OK") ? "OK" : "?")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(tor.torExitCheckStatus.hasPrefix("OK") ? Color(hex: "22C55E") : Color(hex: "F59E0B"))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill((tor.torExitCheckStatus.hasPrefix("OK") ? Color(hex: "22C55E") : Color(hex: "F59E0B")).opacity(0.16)))
                        }
                    }
                    .padding(11)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(isLight ? Color.black.opacity(0.035) : Color.white.opacity(0.05))
                    )
                }
            }
        }
        .padding(16)
        .background(shape.fill(cardBg).overlay(shape.strokeBorder(ThemePalette.hairline(), lineWidth: 0.7)))
    }

    private var routeConnector: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [Color(hex: "7C5CFF").opacity(0.45), Color(hex: "22C55E").opacity(0.55)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(height: 2)
            .padding(.bottom, 16)
            .padding(.horizontal, 2)
    }

    private func routeEndpointNode(icon: String, label: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(Circle().fill(tint.opacity(isLight ? 0.12 : 0.18)))
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(textSecondary)
                .lineLimit(1)
        }
    }

    // MARK: - 3. Bespoke 2×2 Transport Mode Cards + Custom SOCKS5

    private var transportModeGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.t("РЕЖИМ ПОДКЛЮЧЕНИЯ", "CONNECTION MODE"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(textSecondary)
                    .tracking(0.4)
                Spacer()
            }
            .padding(.horizontal, 4)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                modeCard(
                    title: L10n.t("Авто", "Auto"),
                    subtitle: L10n.t("Умный выбор", "Smart route"),
                    symbol: "sparkles",
                    tint: Color(hex: "7C5CFF"),
                    active: settings.torMode == .auto && !tor.isUsingSnowflake
                ) {
                    selectMode(.auto)
                }

                modeCard(
                    title: "VPN + Tor",
                    subtitle: L10n.t("Поверх VPN", "Over your VPN"),
                    symbol: "shield.lefthalf.filled",
                    tint: Color(hex: "22C55E"),
                    active: settings.torMode == .vpnDirect && !tor.isUsingSnowflake
                ) {
                    selectMode(.vpnDirect)
                }

                modeCard(
                    title: L10n.t("Мосты РФ", "RU Bridges"),
                    subtitle: "obfs4 / WebTunnel",
                    symbol: "point.3.connected.trianglepath.dotted",
                    tint: Color(hex: "0A84FF"),
                    active: settings.torMode == .bridges && !tor.isUsingSnowflake
                ) {
                    selectMode(.bridges)
                }

                modeCard(
                    title: "Snowflake",
                    subtitle: L10n.t("WebRTC обход", "Onion Browser"),
                    symbol: "snowflake",
                    tint: Color(hex: "38BDF8"),
                    active: tor.isUsingSnowflake
                ) {
                    Haptics.medium()
                    tor.connectWithSnowflake()
                }
            }

            // Compact Custom SOCKS5 pill switcher
            Button {
                Haptics.selection()
                withAnimation(Motion.snappy()) {
                    if settings.torMode == .customSocks5 {
                        showSocksEditor.toggle()
                    } else {
                        settings.torMode = .customSocks5
                        showSocksEditor = true
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    TelegramSquircleIcon(symbol: "network", colors: [Color(hex: "636366")], size: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.t("Свой SOCKS5 прокси", "Custom SOCKS5 Proxy"))
                            .font(ThemePalette.uiFont(14.5, weight: .medium))
                            .foregroundStyle(textPrimary)
                        Text(settings.torMode == .customSocks5
                             ? "\(settings.customSocksHost):\(settings.customSocksPort)"
                             : "Orbot, Sing-box, Clash")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(textSecondary)
                    }
                    Spacer()
                    Image(systemName: settings.torMode == .customSocks5 ? "checkmark.circle.fill" : "chevron.down")
                        .font(.system(size: settings.torMode == .customSocks5 ? 18 : 12, weight: .semibold))
                        .foregroundStyle(settings.torMode == .customSocks5 ? Color(hex: "22C55E") : textSecondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(cardBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(settings.torMode == .customSocks5 ? Color(hex: "22C55E").opacity(0.45) : ThemePalette.hairline(), lineWidth: 0.75)
                        )
                )
            }
            .buttonStyle(LiquidPressStyle())
        }
    }

    private func selectMode(_ mode: TorMode) {
        Haptics.selection()
        settings.torMode = mode
        if tor.phase.isConnected || tor.phase.isConnecting || tor.isUsingSnowflake {
            tor.connect(resetFailover: true)
        }
    }

    private func modeCard(title: String, subtitle: String, symbol: String, tint: Color, active: Bool, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(active ? tint : tint.opacity(isLight ? 0.14 : 0.20))
                            .frame(width: 34, height: 34)
                        Image(systemName: symbol)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(active ? .white : tint)
                    }
                    Spacer()
                    if active {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(tint)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(ThemePalette.uiFont(14.5, weight: .semibold))
                        .foregroundStyle(textPrimary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(ThemePalette.uiFont(11.5))
                        .foregroundStyle(textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(cardBg)
                    if active {
                        shape.fill(tint.opacity(isLight ? 0.08 : 0.14))
                    }
                    shape.strokeBorder(active ? tint.opacity(0.65) : ThemePalette.hairline(), lineWidth: active ? 1.2 : 0.7)
                }
            }
        }
        .buttonStyle(LiquidPressStyle())
    }

    // MARK: - 4. Quick Actions Grid

    private var quickActionsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            actionTile(
                title: L10n.t("Тест выхода", "Check Exit"),
                subtitle: tor.isVerifyingExit
                    ? L10n.t("Проверка…", "Checking…")
                    : (tor.torExitCheckStatus.isEmpty ? L10n.t("Проверить Tor", "Verify Tor") : (tor.torExitCheckStatus.hasPrefix("OK") ? "Tor OK ✓" : L10n.t("Нет ответа", "No reply"))),
                symbol: tor.torExitCheckStatus.hasPrefix("OK") ? "checkmark.shield.fill" : "network",
                tint: tor.torExitCheckStatus.hasPrefix("OK") ? Color(hex: "22C55E") : Color(hex: "0A84FF"),
                isActive: tor.isVerifyingExit || tor.torExitCheckStatus.hasPrefix("OK")
            ) {
                Haptics.light()
                Task { await tor.verifyTorExit(autoRotateIfDead: false) }
            }

            actionTile(
                title: L10n.t("Спидтест", "Speed Test"),
                subtitle: tor.isSpeedTesting
                    ? L10n.t("Замер…", "Testing…")
                    : (tor.lastSpeedTest?.formattedSpeed ?? L10n.t("Замерить", "Measure")),
                symbol: "speedometer",
                tint: Color(hex: "F59E0B"),
                isActive: tor.isSpeedTesting
            ) {
                Haptics.light()
                Task { await tor.runSpeedTest() }
            }

            Menu {
                ForEach(TorCountryOption.presets) { opt in
                    Button {
                        Haptics.selection()
                        settings.exitCountryCode = opt.code
                        if tor.phase.isConnected { tor.connect() }
                    } label: {
                        HStack {
                            Text("\(opt.flag) \(opt.code.isEmpty ? L10n.t("Авто (быстрый)", "Auto (Fast)") : opt.name)")
                            if settings.exitCountryCode.lowercased() == opt.code {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                actionTileBody(
                    title: L10n.t("Страна выхода", "Exit Country"),
                    subtitle: "\(currentCountryOption.flag) \(currentCountryOption.code.isEmpty ? L10n.t("Авто", "Auto") : currentCountryOption.code.uppercased())",
                    symbol: "globe",
                    tint: Color(hex: "5E5CE6"),
                    isActive: !settings.exitCountryCode.isEmpty
                )
            }
            .buttonStyle(.plain)

            actionTile(
                title: "Kill-Switch",
                subtitle: settings.failClosedKillSwitch ? L10n.t("Строго Tor", "Fail-closed") : L10n.t("Выкл", "Off"),
                symbol: settings.failClosedKillSwitch ? "lock.shield.fill" : "shield.slash",
                tint: settings.failClosedKillSwitch ? Color(hex: "22C55E") : Color(hex: "636366"),
                isActive: settings.failClosedKillSwitch
            ) {
                Haptics.selection()
                settings.failClosedKillSwitch.toggle()
            }
        }
    }

    private func actionTile(title: String, subtitle: String, symbol: String, tint: Color, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            actionTileBody(title: title, subtitle: subtitle, symbol: symbol, tint: tint, isActive: isActive)
        }
        .buttonStyle(LiquidPressStyle())
    }

    private func actionTileBody(title: String, subtitle: String, symbol: String, tint: Color, isActive: Bool) -> some View {
        HStack(spacing: 10) {
            TelegramSquircleIcon(symbol: symbol, colors: [tint], size: 30)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(ThemePalette.uiFont(13.2, weight: .semibold))
                    .foregroundStyle(textPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(ThemePalette.uiFont(11.3))
                    .foregroundStyle(isActive ? tint : textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(cardBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(isActive ? tint.opacity(0.42) : ThemePalette.hairline(), lineWidth: 0.75)
                )
        )
    }

    // MARK: - 5. Bridges Portal Card

    private var bridgesPortalCard: some View {
        let selectedCount = bridgeStore.bridges.filter(\.isSelected).count
        let onlineCount = bridgeStore.bridges.filter { $0.lastStatus == .online }.count
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        return Button {
            Haptics.light()
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                browser.showBridgesSheet = true
            }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: "0EA5A4"), Color(hex: "0284C7")], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 44, height: 44)
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(L10n.t("Мосты и пинг", "Bridges & Ping"))
                        .font(ThemePalette.uiFont(16, weight: .semibold))
                        .foregroundStyle(textPrimary)
                    Text(L10n.t("Выбрано \(selectedCount) из \(bridgeStore.bridges.count) • Онлайн: \(onlineCount)", "Selected \(selectedCount) of \(bridgeStore.bridges.count) • Online: \(onlineCount)"))
                        .font(ThemePalette.uiFont(12))
                        .foregroundStyle(textSecondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(bestBridgeLatencyText)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(onlineCount > 0 ? Color(hex: "22C55E") : textSecondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(textSecondary.opacity(0.6))
                }
            }
            .padding(14)
            .background(shape.fill(cardBg).overlay(shape.strokeBorder(ThemePalette.hairline(), lineWidth: 0.75)))
        }
        .buttonStyle(LiquidPressStyle())
    }

    // MARK: - 6. Custom SOCKS5 Editor Card

    private var customSocksCard: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                TextField("127.0.0.1", text: $settings.customSocksHost)
                    .keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .font(.system(size: 14, design: .monospaced))
                Divider().frame(height: 22)
                TextField("9050", text: $settings.customSocksPort)
                    .keyboardType(.numberPad).frame(width: 68)
                    .font(.system(size: 14, design: .monospaced))
            }
            Divider()
            HStack(spacing: 10) {
                TextField(L10n.t("Логин (опц.)", "User (opt.)"), text: $settings.customSocksUsername)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .font(.system(size: 14))
                Divider().frame(height: 22)
                SecureField(L10n.t("Пароль (Keychain)", "Password"), text: $settings.customSocksPassword)
                    .font(.system(size: 14))
            }
            Button {
                Haptics.medium()
                settings.torMode = .customSocks5
                tor.connect()
            } label: {
                Text(L10n.t("Применить и подключить", "Apply & Connect"))
                    .font(ThemePalette.uiFont(14.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(hex: "0A84FF")))
            }
            .buttonStyle(LiquidPressStyle())
        }
        .padding(14)
        .background(shape.fill(cardBg).overlay(shape.strokeBorder(ThemePalette.hairline(), lineWidth: 0.75)))
    }

    // MARK: - 7. Console-Style Collapsible Core Log

    private var consoleLogCard: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                Haptics.selection()
                withAnimation(Motion.snappy()) { showLogs.toggle() }
            } label: {
                HStack(spacing: 10) {
                    TelegramSquircleIcon(symbol: "terminal.fill", colors: [Color(hex: "3A3A40")], size: 28)
                    Text(L10n.t("Журнал ядра Tor", "Tor Core Log"))
                        .font(ThemePalette.uiFont(15, weight: .medium))
                        .foregroundStyle(textPrimary)
                    Spacer()
                    Text("\(tor.logs.count)")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(textSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(isLight ? Color.black.opacity(0.05) : Color.white.opacity(0.08)))
                    Image(systemName: showLogs ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(textSecondary)
                }
                .padding(13)
            }
            .buttonStyle(.plain)

            if showLogs {
                Divider().opacity(0.4).padding(.horizontal, 12)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("CTor 0.4.9.18 • IPtProxy 5.10.0")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(textSecondary)
                        Spacer()
                        if !tor.logs.isEmpty {
                            Button {
                                UIPasteboard.general.string = tor.logs.joined(separator: "\n")
                                browser.showToast(L10n.t("Лог скопирован", "Log copied"), symbol: "doc.on.doc", style: .success)
                            } label: {
                                Label(L10n.t("Копировать", "Copy"), systemImage: "doc.on.doc")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color(hex: "0A84FF"))
                            }
                        }
                    }
                    if tor.logs.isEmpty {
                        Text(L10n.t("Логи появятся после запуска Tor.", "Logs appear after Tor starts."))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(textSecondary)
                    } else {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(tor.logs.suffix(28).enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(logColor(for: line))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isLight ? Color(hex: "F1F3F6") : Color.black.opacity(0.45)))
                    }
                }
                .padding(12)
            }
        }
        .background(shape.fill(cardBg).overlay(shape.strokeBorder(ThemePalette.hairline(), lineWidth: 0.75)))
    }

    private func logColor(for line: String) -> Color {
        let lower = line.lowercased()
        if lower.contains("[err]") || lower.contains("ошибка") || lower.contains("таймаут") { return Color(hex: "EF4444") }
        if lower.contains("[warn]") || lower.contains("переключение") { return Color(hex: "F59E0B") }
        if lower.contains("100%") || lower.contains("готов") || lower.contains(" ok") { return Color(hex: "22C55E") }
        return textPrimary.opacity(0.82)
    }
}
