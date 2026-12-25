import SwiftUI

struct TorControlSheet: View {
    @ObservedObject var tor: TorManager
    @ObservedObject var bridgeStore: BridgeStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var browser: BrowserStore
    @Environment(\.dismiss) private var dismiss

    @State private var showLogs = false
    @State private var showCustomSocksEditor = false
    @State private var isRotatingCircuit = false

    private var orbColor: Color {
        switch tor.phase {
        case .connected: return ThemePalette.online
        case .connecting: return ThemePalette.warning
        case .error: return ThemePalette.danger
        case .disconnected: return settings.accentPalette.color
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // Big interactive Tor Power Orb + Progress Ring
                    powerOrbSection

                    // Live VPN Detected Smart Banner
                    if tor.isExternalVPNActive {
                        HStack(spacing: 12) {
                            TelegramSquircleIcon(symbol: "checkmark.shield.fill", colors: [Color(hex: "34D399"), Color(hex: "059669")], size: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Внешний VPN обнаружен")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text("Режим «Авто» использует быстрый прямой Tor поверх вашего VPN.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText))
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(cardBackground)
                    }

                    // Mode Switcher
                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeader("РЕЖИМ ПОДКЛЮЧЕНИЯ")
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(TorMode.allCases) { mode in
                                let active = settings.torMode == mode
                                Button {
                                    Haptics.selection()
                                    settings.torMode = mode
                                    if mode == .customSocks5 {
                                        showCustomSocksEditor = true
                                    } else if tor.phase.isConnected || tor.phase.isConnecting {
                                        tor.connect()
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: mode.systemImage)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(active ? .black : .white.opacity(0.85))
                                        Text(mode.shortLabel)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(active ? .black : .white)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(active ? Color.white : ThemePalette.surface(pureOLED: settings.pureOLEDBlack))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                    .strokeBorder(active ? Color.white : ThemePalette.hairline(), lineWidth: 0.8)
                                            )
                                    )
                                }
                                .buttonStyle(LiquidPressStyle())
                            }
                        }

                        Text(settings.torMode.description)
                            .font(.system(size: 12))
                            .foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText))
                            .padding(.horizontal, 4)
                    }

                    // Custom SOCKS5 Editor when selected
                    if settings.torMode == .customSocks5 {
                        customSocksCard
                    }

                    // Quick Actions Row (New Circuit + Bridges + Speed Test)
                    HStack(spacing: 8) {
                        actionPill(
                            title: isRotatingCircuit ? "…" : L10n.t("Цепочка", "Circuit"),
                            symbol: "arrow.triangle.2.circlepath",
                            tint: Color(hex: "60A5FA")
                        ) {
                            isRotatingCircuit = true
                            tor.requestNewCircuit { _ in isRotatingCircuit = false }
                        }
                        actionPill(
                            title: tor.isSpeedTesting ? "Тест…" : L10n.t("Скорость", "Speed"),
                            symbol: "gauge.with.needle.fill",
                            tint: Color(hex: "FBBF24")
                        ) {
                            Task { await tor.runSpeedTest() }
                        }
                        actionPill(
                            title: L10n.t("Мосты", "Bridges"),
                            symbol: "antenna.radiowaves.left.and.right",
                            tint: Color(hex: "34D399")
                        ) {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                browser.showBridgesSheet = true
                            }
                        }
                    }

                    if let speed = tor.lastSpeedTest {
                        HStack {
                            Label("Скорость Tor: \(speed.formattedSpeed)", systemImage: "speedometer")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(ThemePalette.online)
                            Spacer()
                            Text("TTFB ~\(speed.ttfbMs) мс")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(cardBackground)
                    }

                    // Exit Country Picker (Auto or Manual Flags)
                    VStack(alignment: .leading, spacing: 8) {
                        sectionHeader(L10n.t("СТРАНА ВЫХОДА • \(tor.currentNetworkKind.title.uppercased())", "EXIT COUNTRY • \(tor.currentNetworkKind.title.uppercased())"))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(TorCountryOption.presets) { opt in
                                    let active = settings.exitCountryCode.lowercased() == opt.code
                                    Button {
                                        Haptics.selection()
                                        settings.exitCountryCode = opt.code
                                        if tor.phase.isConnected { tor.connect() }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Text(opt.flag)
                                            Text(opt.code.isEmpty ? L10n.t("Авто", "Auto") : opt.code.uppercased())
                                                .font(.system(size: 12.5, weight: .semibold))
                                        }
                                        .foregroundStyle(active ? .black : .white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Capsule().fill(active ? Color.white : ThemePalette.surface(pureOLED: settings.pureOLEDBlack)))
                                    }
                                    .buttonStyle(LiquidPressStyle())
                                }
                            }
                        }
                    }

                    // Active 3-Hop Circuit Inspector
                    circuitCard

                    // Metrics + Sparkline
                    metricsCard

                    // Expandable Logs
                    DisclosureGroup(isExpanded: $showLogs) {
                        VStack(alignment: .leading, spacing: 4) {
                            if tor.logs.isEmpty {
                                Text("Логи появятся после запуска Tor.")
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                            } else {
                                ForEach(Array(tor.logs.suffix(25).enumerated()), id: \.offset) { _, line in
                                    Text(line)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.78))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .padding(.top, 8)
                    } label: {
                        HStack(spacing: 10) {
                            TelegramSquircleIcon(symbol: "terminal.fill", colors: [Color(hex: "4B5563"), Color(hex: "1F2937")], size: 28)
                            Text("Журнал ядра Tor")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                            Spacer()
                            Text("\(tor.logs.count)")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                        }
                    }
                    .tint(.white)
                    .padding(14)
                    .background(cardBackground)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 32)
                .padding(.top, 8)
            }
            .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
            .navigationTitle("Управление Tor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await tor.measureLocalTorRTT() }
                        tor.refreshCircuits()
                        Haptics.light()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var powerOrbSection: some View {
        VStack(spacing: 14) {
            Button {
                Haptics.medium()
                tor.toggleConnection()
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [orbColor.opacity(0.24), Color.clear],
                                center: .center,
                                startRadius: 10,
                                endRadius: 88
                            )
                        )
                        .frame(width: 158, height: 158)

                    Circle()
                        .stroke(Color.white.opacity(0.10), lineWidth: 5)
                        .frame(width: 124, height: 124)

                    if case .connecting(let progress, _) = tor.phase {
                        Circle()
                            .trim(from: 0, to: CGFloat(max(0.05, Double(progress) / 100.0)))
                            .stroke(orbColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 124, height: 124)
                            .animation(.easeOut(duration: 0.35), value: progress)
                    } else if tor.phase.isConnected {
                        Circle()
                            .stroke(ThemePalette.online.opacity(0.85), lineWidth: 4.5)
                            .frame(width: 124, height: 124)
                    }

                    LiquidGlassBackground(shape: Circle(), tintOpacity: 0.65, interactive: true)
                        .frame(width: 108, height: 108)

                    VStack(spacing: 6) {
                        OnionShieldGlyph(statusColor: orbColor, size: 32)
                        Text(tor.phase.isConnected ? "Выкл" : (tor.phase.isConnecting ? "Стоп" : "Пуск"))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
            }
            .buttonStyle(LiquidPressStyle())

            VStack(spacing: 4) {
                Text(tor.phase.statusText)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                Text(tor.summaryLine)
                    .font(.system(size: 13.5))
                    .foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 8)
    }

    private var circuitCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("АКТИВНАЯ ЦЕПОЧКА")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                Spacer()
                if tor.socksPort > 0 {
                    Text("SOCKS5 :\(tor.socksPort)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }

            if tor.circuitHops.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: tor.phase.isConnected ? "network" : "lock.shield")
                        .foregroundStyle(.white.opacity(0.5))
                    Text(tor.phase.isConnected ? "Цепочка строится — нажмите ↻ выше." : "Включите Tor, чтобы увидеть 3 узла шифрования.")
                        .font(.system(size: 13))
                        .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                }
            } else {
                ForEach(Array(tor.circuitHops.enumerated()), id: \.element.id) { idx, hop in
                    HStack(spacing: 12) {
                        Text(hop.flagEmoji)
                            .font(.system(size: 20))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(hop.role): \(hop.nickname)")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                            Text("\(hop.countryName) • \(hop.ip)")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                        }
                        Spacer()
                        Circle()
                            .fill(idx == 2 ? ThemePalette.online : Color.white.opacity(0.45))
                            .frame(width: 7, height: 7)
                    }
                    if idx < tor.circuitHops.count - 1 {
                        Divider().overlay(ThemePalette.hairline())
                    }
                }
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    private var metricsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ПИНГ И ЗАЩИТА")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                    Text(tor.currentLatencyMs > 0 ? "\(tor.currentLatencyMs) мс" : "— мс")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Блокировано")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                    Text("\(settings.totalBlockedTrackers) трекеров")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ThemePalette.online)
                }
            }

            LatencySparkline(samples: tor.latencySamples, strokeColor: orbColor)
                .frame(height: 44)

            HStack {
                Text("Активные мосты: \(bridgeStore.selectedBridges().count)")
                    .font(.system(size: 12))
                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                Spacer()
                Text("Kill-Switch: \(settings.failClosedKillSwitch ? "Вкл" : "Выкл")")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(settings.failClosedKillSwitch ? ThemePalette.online : ThemePalette.warning)
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    private var customSocksCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("НАСТРОЙКИ СВОЕГО SOCKS5")
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    TextField("127.0.0.1", text: $settings.customSocksHost)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
                        .foregroundStyle(.white)
                    TextField("9050", text: $settings.customSocksPort)
                        .keyboardType(.numberPad)
                        .frame(width: 90)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
                        .foregroundStyle(.white)
                }
                HStack(spacing: 10) {
                    TextField("Логин (опц.)", text: $settings.customSocksUsername)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
                        .foregroundStyle(.white)
                    SecureField("Пароль (опц.)", text: $settings.customSocksPassword)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
                        .foregroundStyle(.white)
                }
                Button {
                    tor.connect()
                } label: {
                    Text("Применить и проверить")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 11).fill(Color.white))
                }
                .buttonStyle(LiquidPressStyle())
            }
            .padding(14)
            .background(cardBackground)
        }
    }

    private func actionPill(title: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(cardBackground)
        }
        .buttonStyle(LiquidPressStyle())
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
            .padding(.horizontal, 4)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(ThemePalette.surface(pureOLED: settings.pureOLEDBlack))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(ThemePalette.hairline(), lineWidth: 0.7)
            )
    }
}
