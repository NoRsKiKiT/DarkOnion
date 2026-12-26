import SwiftUI

struct TorControlSheet: View {
    @ObservedObject var tor: TorManager
    @ObservedObject var bridgeStore: BridgeStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var browser: BrowserStore
    @Environment(\.dismiss) private var dismiss

    @State private var showLogs = false
    @State private var isRotatingCircuit = false

    private var bg: Color { ThemePalette.background(mode: settings.themeMode) }
    private var cardBg: Color { ThemePalette.surface(mode: settings.themeMode) }
    private var textPrimary: Color { ThemePalette.primaryText(highContrast: settings.highContrastText) }
    private var textSecondary: Color { ThemePalette.secondaryText(highContrast: settings.highContrastText) }
    private var isLight: Bool { settings.themeMode == .light }

    private var powerAccent: Color {
        switch tor.phase {
        case .connected: return Color(hex: "30B866")
        case .connecting: return Color(hex: "FF9500")
        case .error: return Color(hex: "E5484D")
        case .disconnected: return isLight ? Color(hex: "E5E5EA") : Color(hex: "2C2C2E")
        }
    }

    private var currentCountryLabel: String {
        if let opt = TorCountryOption.presets.first(where: { $0.code == settings.exitCountryCode.lowercased() }) {
            return opt.code.isEmpty ? L10n.t("Авто", "Auto") : "\(opt.flag) \(opt.code.uppercased())"
        }
        return settings.exitCountryCode.isEmpty ? L10n.t("Авто", "Auto") : settings.exitCountryCode.uppercased()
    }

    var body: some View {
        NavigationStack {
            List {
                // Hero iOS Power Control Card
                Section {
                    heroPowerCard
                        .listRowBackground(cardBg)
                }

                // Mode Switcher (Auto / Custom Bridges / VPN / SOCKS5) + Bridges Shortcut
                Section(L10n.t("РЕЖИМ И МОСТЫ", "MODE & BRIDGES")) {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker(L10n.t("Режим", "Mode"), selection: $settings.torMode) {
                            ForEach(TorMode.allCases) { mode in
                                Text(mode.shortLabel).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: settings.torMode) { _, newMode in
                            Haptics.selection()
                            if newMode != .customSocks5 && (tor.phase.isConnected || tor.phase.isConnecting) {
                                tor.connect()
                            }
                        }

                        Text(settings.torMode.description)
                            .font(ThemePalette.uiFont(12))
                            .foregroundStyle(textSecondary)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(cardBg)

                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                            browser.showBridgesSheet = true
                        }
                    } label: {
                        HStack(spacing: 12) {
                            TelegramSquircleIcon(symbol: "antenna.radiowaves.left.and.right", colors: [Color(hex: "0A84FF")], size: 28)
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(settings.torMode == .bridges
                                     ? L10n.t("Свои мосты и пинг", "Custom Bridges & Ping")
                                     : L10n.t("Мосты РФ (авто-обновление)", "RU Bridges (Auto-update)"))
                                    .font(ThemePalette.uiFont(15, weight: .regular))
                                    .foregroundStyle(textPrimary)
                                Text(bridgeStore.selectedBridges().isEmpty
                                     ? L10n.t("Автоматический выбор лучшего", "Auto-pick fastest bridge")
                                     : L10n.t("Выбрано: \(bridgeStore.selectedBridges().count) из \(bridgeStore.bridges.count)", "Selected: \(bridgeStore.selectedBridges().count) of \(bridgeStore.bridges.count)"))
                                    .font(ThemePalette.uiFont(11.5))
                                    .foregroundStyle(textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary.opacity(0.55))
                        }
                    }
                    .listRowBackground(cardBg)

                    Button {
                        Haptics.medium()
                        tor.connectWithSnowflake()
                    } label: {
                        HStack(spacing: 12) {
                            TelegramSquircleIcon(symbol: "snowflake", colors: [Color(hex: "38BDF8")], size: 30)
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text("Snowflake (WebRTC)")
                                    .font(ThemePalette.uiFont(15, weight: .regular))
                                    .foregroundStyle(textPrimary)
                                Text(L10n.t("Резервный обход как в Onion Browser", "Backup censorship bypass like Onion Browser"))
                                    .font(ThemePalette.uiFont(11.5))
                                    .foregroundStyle(textSecondary)
                            }
                            Spacer()
                            if tor.isUsingSnowflake && (tor.phase.isConnected || tor.phase.isConnecting) {
                                Circle().fill(tor.phase.isConnected ? ThemePalette.online : ThemePalette.warning).frame(width: 8, height: 8)
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color(hex: "38BDF8"))
                            }
                        }
                    }
                    .listRowBackground(cardBg)

                    if tor.isExternalVPNActive {
                        HStack(spacing: 12) {
                            TelegramSquircleIcon(symbol: "checkmark.shield.fill", colors: [Color(hex: "30B866")], size: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tor.detectedVPNInterface.isEmpty
                                     ? L10n.t("Внешний VPN активен", "External VPN Active")
                                     : L10n.t("Внешний VPN (\(tor.detectedVPNInterface))", "External VPN (\(tor.detectedVPNInterface))"))
                                    .font(ThemePalette.uiFont(14.5, weight: .medium))
                                    .foregroundStyle(textPrimary)
                                Text(L10n.t("Tor работает поверх вашего VPN", "Tor routes over your VPN"))
                                    .font(ThemePalette.uiFont(11.5))
                                    .foregroundStyle(textSecondary)
                            }
                            Spacer()
                        }
                        .listRowBackground(cardBg)
                    }
                }

                if settings.torMode == .customSocks5 {
                    Section(L10n.t("СВОЙ SOCKS5", "CUSTOM SOCKS5")) {
                        customSocksFields
                            .listRowBackground(cardBg)
                    }
                }

                // 2x2 iOS Control Center Quick Grid
                Section {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        controlTile(
                            title: L10n.t("Новая цепочка", "New Circuit"),
                            subtitle: isRotatingCircuit ? L10n.t("Обновление…", "Rotating…") : L10n.t("Сменить IP", "Rotate IP"),
                            symbol: "arrow.triangle.2.circlepath",
                            tint: Color(hex: "0A84FF"),
                            isActive: isRotatingCircuit
                        ) {
                            isRotatingCircuit = true
                            Haptics.light()
                            tor.requestNewCircuit { _ in isRotatingCircuit = false }
                        }

                        controlTile(
                            title: L10n.t("Спидтест", "Speed Test"),
                            subtitle: tor.isSpeedTesting
                                ? L10n.t("Замер…", "Testing…")
                                : (tor.lastSpeedTest?.formattedSpeed ?? L10n.t("Проверить", "Measure")),
                            symbol: "speedometer",
                            tint: Color(hex: "FF9500"),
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
                                        Text("\(opt.flag) \(opt.code.isEmpty ? L10n.t("Авто", "Auto") : opt.code.uppercased())")
                                        if settings.exitCountryCode.lowercased() == opt.code {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            controlTileContent(
                                title: L10n.t("Страна выхода", "Exit Country"),
                                subtitle: currentCountryLabel,
                                symbol: "globe",
                                tint: Color(hex: "5E5CE6"),
                                isActive: !settings.exitCountryCode.isEmpty
                            )
                        }
                        .buttonStyle(.plain)

                        controlTile(
                            title: "Kill-Switch",
                            subtitle: settings.failClosedKillSwitch ? L10n.t("Строго Tor", "Fail-closed") : L10n.t("Выкл", "Off"),
                            symbol: settings.failClosedKillSwitch ? "lock.shield.fill" : "shield.slash",
                            tint: settings.failClosedKillSwitch ? Color(hex: "30B866") : Color(hex: "636366"),
                            isActive: settings.failClosedKillSwitch
                        ) {
                            Haptics.selection()
                            settings.failClosedKillSwitch.toggle()
                        }
                    }
                    .padding(.vertical, 2)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                }

                // Active Circuit & Protection Summary
                Section(L10n.t("СОСТОЯНИЕ И ЗАЩИТА", "STATUS & SHIELD")) {
                    if tor.phase.isConnected {
                        HStack(spacing: 12) {
                            TelegramSquircleIcon(
                                symbol: tor.torExitCheckStatus.hasPrefix("OK") ? "checkmark.circle.fill" : "network",
                                colors: [tor.torExitCheckStatus.hasPrefix("OK") ? Color(hex: "30B866") : Color(hex: "0A84FF")],
                                size: 28
                            )
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(L10n.t("Проверка канала Tor", "Tor Traffic Check"))
                                    .font(ThemePalette.uiFont(14.5, weight: .medium))
                                    .foregroundStyle(textPrimary)
                                Text(tor.isVerifyingExit
                                     ? L10n.t("Проверяем трафик…", "Verifying traffic…")
                                     : (tor.torExitCheckStatus.isEmpty ? L10n.t("Нажмите для проверки .onion/выхода", "Tap to verify exit routing") : tor.torExitCheckStatus))
                                    .font(ThemePalette.uiFont(11.5))
                                    .foregroundStyle(tor.torExitCheckStatus.hasPrefix("OK") ? ThemePalette.online : textSecondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            if tor.isVerifyingExit {
                                ProgressView().controlSize(.small)
                            } else {
                                Button(L10n.t("Тест", "Test")) {
                                    Haptics.light()
                                    Task { await tor.verifyTorExit(autoRotateIfDead: false) }
                                }
                                .font(ThemePalette.uiFont(12.5, weight: .semibold))
                                .foregroundStyle(Color(hex: "0A84FF"))
                            }
                        }
                        .listRowBackground(cardBg)
                    }
                    circuitSectionContent
                        .listRowBackground(cardBg)
                    protectionSummaryRow
                        .listRowBackground(cardBg)
                }

                // Collapsible Tor Core Log
                Section {
                    DisclosureGroup(isExpanded: $showLogs) {
                        VStack(alignment: .leading, spacing: 4) {
                            if tor.logs.isEmpty {
                                Text(L10n.t("Логи появятся после запуска Tor.", "Logs appear after Tor starts."))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(textSecondary)
                            } else {
                                Button {
                                    UIPasteboard.general.string = tor.logs.joined(separator: "\n")
                                    browser.showToast(L10n.t("Лог скопирован", "Log copied"), symbol: "doc.on.doc", style: .success)
                                } label: {
                                    Label(L10n.t("Скопировать лог", "Copy Log"), systemImage: "doc.on.doc")
                                        .font(ThemePalette.uiFont(12, weight: .semibold))
                                        .foregroundStyle(Color(hex: "0A84FF"))
                                }
                                .padding(.bottom, 4)
                                ForEach(Array(tor.logs.suffix(24).enumerated()), id: \.offset) { _, line in
                                    Text(line)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(textPrimary.opacity(0.84))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .padding(.top, 6)
                    } label: {
                        HStack(spacing: 10) {
                            TelegramSquircleIcon(symbol: "terminal.fill", colors: [Color(hex: "48484A")], size: 28)
                            Text(L10n.t("Журнал ядра Tor", "Tor Core Log"))
                                .font(ThemePalette.uiFont(15))
                                .foregroundStyle(textPrimary)
                            Spacer()
                            Text("\(tor.logs.count)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(textSecondary)
                        }
                    }
                    .tint(textPrimary)
                    .listRowBackground(cardBg)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .scrollContentBackground(.hidden)
            .background(bg.ignoresSafeArea())
            .navigationTitle(L10n.t("Управление Tor", "Tor Control"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        tor.refreshVPNStatus()
                        tor.syncTorLogFile()
                        Task { await tor.measureLocalTorRTT() }
                        tor.refreshCircuits()
                        Haptics.light()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(textPrimary.opacity(0.85))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(textPrimary)
                }
            }
            .onAppear {
                tor.syncTorLogFile()
                if case .error = tor.phase { showLogs = true }
            }
            .onChange(of: tor.phase) { _, newPhase in
                if case .error = newPhase {
                    tor.syncTorLogFile()
                    showLogs = true
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }

    private var heroPowerCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(powerAccent)
                            .frame(width: 8, height: 8)
                        Text(tor.phase.statusText)
                            .font(ThemePalette.uiFont(19, weight: .bold))
                            .foregroundStyle(textPrimary)
                    }
                    Text(tor.phase.isConnected
                         ? "\(settings.torMode.shortLabel) • \(tor.currentLatencyMs > 0 ? "\(tor.currentLatencyMs) мс" : tor.activeTransportLabel) • \(tor.currentNetworkKind.title)"
                         : tor.summaryLine)
                        .font(ThemePalette.uiFont(12.5))
                        .foregroundStyle(textSecondary)
                        .lineLimit(3)
                }
                Spacer(minLength: 8)

                // Clean minimalist iOS Power Toggle Button
                Button {
                    Haptics.medium()
                    tor.toggleConnection()
                } label: {
                    ZStack {
                        Circle()
                            .fill(powerAccent)
                            .frame(width: 54, height: 54)
                        if case .connecting(let progress, _) = tor.phase {
                            Circle()
                                .trim(from: 0, to: CGFloat(max(0.08, Double(progress) / 100.0)))
                                .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .frame(width: 46, height: 46)
                                .animation(.easeOut(duration: 0.3), value: progress)
                        }
                        Image(systemName: "power")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle((tor.phase == .disconnected && isLight) ? Color.black : Color.white)
                    }
                }
                .buttonStyle(LiquidPressStyle())
                .accessibilityLabel(tor.phase.isConnected ? L10n.t("Выключить Tor", "Disconnect Tor") : L10n.t("Подключить Tor", "Connect Tor"))
            }

            if case .connecting(let progress, let summary) = tor.phase {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: Double(progress) / 100.0)
                        .tint(Color(hex: "FF9500"))
                    Text("\(progress)% • \(summary)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(textSecondary)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func controlTile(title: String, subtitle: String, symbol: String, tint: Color, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            controlTileContent(title: title, subtitle: subtitle, symbol: symbol, tint: tint, isActive: isActive)
        }
        .buttonStyle(LiquidPressStyle())
    }

    private func controlTileContent(title: String, subtitle: String, symbol: String, tint: Color, isActive: Bool) -> some View {
        HStack(spacing: 9) {
            TelegramSquircleIcon(symbol: symbol, colors: [tint], size: 30)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(ThemePalette.uiFont(12.8, weight: .semibold))
                    .foregroundStyle(textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                Text(subtitle)
                    .font(ThemePalette.uiFont(11.2))
                    .foregroundStyle(isActive ? tint : textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(cardBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(isActive ? tint.opacity(0.35) : ThemePalette.hairline(), lineWidth: 0.7)
                )
        )
    }

    private var circuitSectionContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.t("Цепочка узлов", "Circuit Hops"))
                    .font(ThemePalette.uiFont(14, weight: .semibold))
                    .foregroundStyle(textPrimary)
                Spacer()
                if tor.socksPort > 0 {
                    Text("127.0.0.1:\(tor.socksPort)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(textSecondary)
                }
            }
            if tor.circuitHops.isEmpty {
                Text(tor.phase.isConnected
                     ? L10n.t("Цепочка строится — нажмите ↻", "Building circuit — tap ↻")
                     : L10n.t("Включите Tor, чтобы увидеть 3 узла шифрования", "Enable Tor to inspect 3 encrypted hops"))
                    .font(ThemePalette.uiFont(12.5))
                    .foregroundStyle(textSecondary)
            } else {
                // Onion Browser-style visual hop chain bar
                HStack(spacing: 4) {
                    circuitPill(L10n.t("Ты", "You"), tint: Color(hex: "0A84FF"))
                    ForEach(Array(tor.circuitHops.enumerated()), id: \.element.id) { idx, hop in
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(textSecondary.opacity(0.6))
                        circuitPill(hop.flagEmoji, tint: idx == tor.circuitHops.count - 1 ? Color(hex: "30B866") : Color(hex: "7C5CFF"))
                    }
                    Image(systemName: "arrow.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(textSecondary.opacity(0.6))
                    circuitPill(".onion", tint: Color(hex: "FF9500"))
                }
                .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(tor.circuitHops.enumerated()), id: \.element.id) { idx, hop in
                        HStack(spacing: 10) {
                            Text(hop.flagEmoji).font(.system(size: 18))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(hop.role): \(hop.nickname)")
                                    .font(ThemePalette.uiFont(13.5, weight: .medium))
                                    .foregroundStyle(textPrimary)
                                Text("\(hop.countryName) • \(hop.ip)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(textSecondary)
                            }
                            Spacer()
                            Circle()
                                .fill(idx == 2 ? Color(hex: "30B866") : textSecondary.opacity(0.45))
                                .frame(width: 6, height: 6)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 3)
        .animation(Motion.snappy(), value: tor.circuitHops.count)
    }

    private func circuitPill(_ label: String, tint: Color) -> some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(label.count <= 2 && label != "Ты" ? textPrimary : tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Capsule().fill(tint.opacity(isLight ? 0.14 : 0.20)))
            .overlay(Capsule().strokeBorder(tint.opacity(0.32), lineWidth: 0.6))
    }

    private var protectionSummaryRow: some View {
        let total = settings.totalBlockedTrackers + settings.totalBlockedRedirects
        return HStack(spacing: 12) {
            TelegramSquircleIcon(symbol: "hand.raised.fill", colors: [Color(hex: "E5484D")], size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text("AdBlock • \(settings.adBlockMode.title)")
                    .font(ThemePalette.uiFont(14.5, weight: .medium))
                    .foregroundStyle(textPrimary)
                Text("Cookies: \(settings.cookieBannerMode.title)")
                    .font(ThemePalette.uiFont(11.5))
                    .foregroundStyle(textSecondary)
            }
            Spacer()
            Text("\(total)")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(hex: "30B866"))
        }
    }

    private var customSocksFields: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                TextField("127.0.0.1", text: $settings.customSocksHost)
                    .keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                Divider()
                TextField("9050", text: $settings.customSocksPort)
                    .keyboardType(.numberPad).frame(width: 72)
            }
            Divider()
            HStack(spacing: 10) {
                TextField(L10n.t("Логин (опц.)", "User (opt.)"), text: $settings.customSocksUsername)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                Divider()
                SecureField(L10n.t("Пароль (Keychain)", "Password (Keychain)"), text: $settings.customSocksPassword)
            }
            Button {
                Haptics.medium()
                tor.connect()
            } label: {
                Text(L10n.t("Применить и подключить", "Apply & Connect"))
                    .font(ThemePalette.uiFont(14.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: "0A84FF")))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }
}
