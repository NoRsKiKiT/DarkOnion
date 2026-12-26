import SwiftUI

struct BridgesView: View {
    @ObservedObject var bridgeStore: BridgeStore
    @ObservedObject var tor: TorManager
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var selectedFilter: BridgeTransport = .all
    @State private var showAddSheet = false
    @State private var showFeedURLSheet = false
    @State private var pasteInput = ""
    @State private var customFeedDraft = ""
    @State private var showExportSheet = false

    private var isLight: Bool { settings.themeMode == .light }
    private var bg: Color { ThemePalette.background(mode: settings.themeMode) }
    private var cardBg: Color { ThemePalette.surface(mode: settings.themeMode) }
    private var textPrimary: Color { ThemePalette.primaryText(highContrast: settings.highContrastText) }
    private var textSecondary: Color { ThemePalette.secondaryText(highContrast: settings.highContrastText) }

    private var filteredBridges: [TorBridge] {
        bridgeStore.bridges.filter { b in
            switch selectedFilter {
            case .all: return true
            case .custom: return b.isCustom
            default: return b.transport == selectedFilter
            }
        }
    }

    private var onlineCount: Int {
        bridgeStore.bridges.filter { $0.lastStatus == .online }.count
    }

    private var bestPingMs: Int? {
        bridgeStore.bridges.compactMap { $0.lastStatus == .online ? $0.latencyMs : nil }.min()
    }

    private var selectedTotalCount: Int {
        bridgeStore.bridges.filter(\.isSelected).count
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 14) {
                        summaryHeroCard
                        filterStrip
                        feedSourceRow
                        bridgesListSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 92)
                }

                // Floating sleek bottom action dock
                bottomActionDock
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            .background(bg.ignoresSafeArea())
            .navigationTitle(L10n.t("Мосты Tor", "Tor Bridges"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button(L10n.t("Выбрать все в фильтре", "Select all shown"), systemImage: "checkmark.circle.fill") {
                            bridgeStore.setSelectionForAll(matching: selectedFilter, selected: true)
                        }
                        Button(L10n.t("Снять выбор со всех", "Clear selection"), systemImage: "circle") {
                            bridgeStore.setSelectionForAll(matching: selectedFilter, selected: false)
                        }
                        Divider()
                        Button(L10n.t("Проверить только пинг", "Ping only"), systemImage: "antenna.radiowaves.left.and.right") {
                            Task { await bridgeStore.testBridges(filter: selectedFilter, limit: 35, autoSelectBest: false) }
                        }
                        Button(L10n.t("Поделиться списком", "Share list"), systemImage: "square.and.arrow.up") {
                            showExportSheet = true
                        }
                        Divider()
                        Button(L10n.t("Переподключить Tor с выбранными", "Reconnect Tor with selected"), systemImage: "bolt.fill") {
                            settings.torMode = .bridges
                            tor.connect()
                            dismiss()
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(textPrimary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(settings.accentPalette.color)
                }
            }
            .sheet(isPresented: $showAddSheet) { addCustomBridgeSheet }
            .sheet(isPresented: $showFeedURLSheet) { customFeedSheet }
            .sheet(isPresented: $showExportSheet) { ShareSheet(items: [bridgeStore.exportText()]) }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }

    // MARK: - 1. Hero Summary & Action Card

    private var summaryHeroCard: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return VStack(spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("База мостов", "Bridge Pool"))
                        .font(ThemePalette.uiFont(19, weight: .bold))
                        .foregroundStyle(textPrimary)
                    Text(bridgeStore.lastSourceName)
                        .font(ThemePalette.uiFont(12))
                        .foregroundStyle(textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: tor.currentNetworkKind == .wifi ? "wifi" : "antenna.radiowaves.left.and.right")
                        .font(.system(size: 10.5, weight: .bold))
                    Text(tor.currentNetworkKind.title)
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Color(hex: "0EA5A4"))
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(Capsule().fill(Color(hex: "0EA5A4").opacity(isLight ? 0.12 : 0.18)))
            }

            // 3 Telemetry Mini-Metrics
            HStack(spacing: 0) {
                statPill(label: L10n.t("ВЫБРАНО", "SELECTED"), value: "\(selectedTotalCount)/\(bridgeStore.bridges.count)", color: textPrimary)
                Divider().frame(height: 26).opacity(0.35)
                statPill(label: L10n.t("ОНЛАЙН", "ONLINE"), value: "\(onlineCount)", color: onlineCount > 0 ? Color(hex: "22C55E") : textSecondary)
                Divider().frame(height: 26).opacity(0.35)
                statPill(label: L10n.t("ЛУЧШИЙ", "BEST"), value: bestPingMs.map { L10n.t("\($0) мс", "\($0) ms") } ?? "—", color: bestPingMs != nil ? Color(hex: "22C55E") : textSecondary)
            }
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isLight ? Color.black.opacity(0.035) : Color.white.opacity(0.05)))

            // Two primary action buttons
            HStack(spacing: 10) {
                primaryActionPill(
                    title: bridgeStore.isUpdating ? L10n.t("Обновление…", "Updating…") : L10n.t("Обновить базу", "Update Feed"),
                    symbol: "arrow.triangle.2.circlepath",
                    colors: [Color(hex: "3B82F6"), Color(hex: "2563EB")],
                    disabled: bridgeStore.isUpdating
                ) {
                    Task { await bridgeStore.updateFromNetwork() }
                }

                primaryActionPill(
                    title: bridgeStore.isTesting ? L10n.t("Тест пинга…", "Testing…") : L10n.t("Пинг и авто", "Ping & Best"),
                    symbol: "speedometer",
                    colors: [Color(hex: "22C55E"), Color(hex: "16A34A")],
                    disabled: bridgeStore.isTesting
                ) {
                    Task { await bridgeStore.testBridges(filter: selectedFilter, limit: 30, autoSelectBest: true) }
                }
            }

            if bridgeStore.isTesting {
                VStack(spacing: 4) {
                    ProgressView(value: bridgeStore.testProgress)
                        .tint(Color(hex: "22C55E"))
                    Text("\(Int((bridgeStore.testProgress * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(textSecondary)
                }
            } else if let msg = bridgeStore.lastStatusMessage, !msg.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(hex: "0A84FF"))
                    Text(msg)
                        .font(ThemePalette.uiFont(12))
                        .foregroundStyle(textSecondary)
                        .lineLimit(2)
                    Spacer()
                }
            }
        }
        .padding(16)
        .background {
            ZStack {
                shape.fill(cardBg)
                shape.fill(
                    RadialGradient(
                        colors: [Color(hex: "0EA5A4").opacity(isLight ? 0.12 : 0.18), .clear],
                        center: .topTrailing,
                        startRadius: 8,
                        endRadius: 210
                    )
                )
                shape.strokeBorder(ThemePalette.hairline(), lineWidth: 0.75)
            }
        }
    }

    private func statPill(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 2.5) {
            Text(label)
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(textSecondary)
                .tracking(0.5)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 2. Filter Chips + Quick Selection Controls

    private var filterStrip: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(BridgeTransport.allCases) { transport in
                        let count = bridgeStore.bridges.filter { b in
                            switch transport {
                            case .all: return true
                            case .custom: return b.isCustom
                            default: return b.transport == transport
                            }
                        }.count
                        let active = selectedFilter == transport
                        Button {
                            Haptics.selection()
                            withAnimation(Motion.snappy()) { selectedFilter = transport }
                        } label: {
                            HStack(spacing: 5) {
                                Text(transport.title)
                                    .font(ThemePalette.uiFont(12.5, weight: .semibold))
                                if count > 0 {
                                    Text("\(count)")
                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                        .opacity(active ? 0.85 : 0.55)
                                }
                            }
                            .foregroundStyle(active ? (isLight ? .white : .black) : textPrimary.opacity(0.88))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7.5)
                            .background(
                                Capsule().fill(active ? (isLight ? Color.black : Color.white) : cardBg)
                            )
                            .overlay(
                                Capsule().strokeBorder(active ? Color.clear : ThemePalette.hairline(), lineWidth: 0.65)
                            )
                        }
                        .buttonStyle(LiquidPressStyle())
                    }
                }
            }

            let allShownSelected = !filteredBridges.isEmpty && filteredBridges.allSatisfy(\.isSelected)
            HStack {
                Text("\(filteredBridges.count) \(L10n.t("мостов показано", "bridges shown"))")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(textSecondary)
                Spacer()
                if !filteredBridges.isEmpty {
                    Button {
                        Haptics.selection()
                        bridgeStore.setSelectionForAll(matching: selectedFilter, selected: !allShownSelected)
                    } label: {
                        Text(allShownSelected ? L10n.t("Снять все", "Clear all") : L10n.t("Выбрать все", "Select all"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(allShownSelected ? textSecondary : Color(hex: "0A84FF"))
                    }
                }
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - 3. Custom Feed Source Row

    private var feedSourceRow: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            customFeedDraft = settings.bridgeFeedURL
            showFeedURLSheet = true
        } label: {
            HStack(spacing: 12) {
                TelegramSquircleIcon(symbol: "link", colors: [Color(hex: "8B5CF6"), Color(hex: "5B21B6")], size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("Источник автообновления", "Auto-update feed URL"))
                        .font(ThemePalette.uiFont(14.5, weight: .medium))
                        .foregroundStyle(textPrimary)
                    Text(settings.bridgeFeedURL.isEmpty ? "GitLab РФ + GitHub + Tor Moat" : settings.bridgeFeedURL)
                        .font(.system(size: 11.5))
                        .foregroundStyle(textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(textSecondary.opacity(0.6))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(shape.fill(cardBg).overlay(shape.strokeBorder(ThemePalette.hairline(), lineWidth: 0.7)))
        }
        .buttonStyle(LiquidPressStyle())
    }

    // MARK: - 4. Modern Bridge Cards

    private var bridgesListSection: some View {
        LazyVStack(spacing: 9) {
            if filteredBridges.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                        .font(.system(size: 28))
                        .foregroundStyle(textSecondary.opacity(0.6))
                    Text(L10n.t("В этой категории пока нет мостов", "No bridges in this filter"))
                        .font(ThemePalette.uiFont(14))
                        .foregroundStyle(textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(cardBg))
            } else {
                ForEach(filteredBridges) { bridge in
                    bridgeCard(bridge)
                }
            }
        }
    }

    private func bridgeCard(_ bridge: TorBridge) -> some View {
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        let tColor = transportColor(bridge.transport)

        return Button {
            Haptics.selection()
            bridgeStore.toggleSelection(for: bridge)
        } label: {
            HStack(spacing: 12) {
                // Selection orb
                ZStack {
                    Circle()
                        .strokeBorder(bridge.isSelected ? Color(hex: "22C55E") : textSecondary.opacity(0.35), lineWidth: 1.8)
                        .frame(width: 24, height: 24)
                    if bridge.isSelected {
                        Circle()
                            .fill(Color(hex: "22C55E"))
                            .frame(width: 24, height: 24)
                        Image(systemName: "checkmark")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(bridge.transport.title)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(tColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(tColor.opacity(isLight ? 0.12 : 0.18)))

                        if bridge.isCustom {
                            Text(L10n.t("МОЙ", "CUSTOM"))
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color(hex: "FBBF24")))
                        }

                        if bridge.workedOnWifi {
                            Image(systemName: "wifi")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(Color(hex: "22C55E"))
                        }
                        if bridge.workedOnCellular {
                            Image(systemName: "cellularbars")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(Color(hex: "22C55E"))
                        }

                        Text(bridge.shortFingerprint)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(textSecondary)
                            .lineLimit(1)
                    }
                    Text(bridge.displayAddress)
                        .font(.system(size: 13.8, weight: .semibold, design: .monospaced))
                        .foregroundStyle(textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 6)

                latencySignalBadge(for: bridge)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 12)
            .background {
                ZStack {
                    shape.fill(cardBg)
                    if bridge.isSelected {
                        shape.fill(Color(hex: "22C55E").opacity(isLight ? 0.045 : 0.07))
                    }
                    shape.strokeBorder(
                        bridge.isSelected ? Color(hex: "22C55E").opacity(0.36) : ThemePalette.hairline(),
                        lineWidth: 0.75
                    )
                }
            }
        }
        .buttonStyle(LiquidPressStyle())
        .contextMenu {
            Button(L10n.t("Оставить только этот", "Use only this bridge"), systemImage: "star.fill") {
                bridgeStore.selectOnly(bridge)
            }
            Button(L10n.t("Копировать строку", "Copy bridge line"), systemImage: "doc.on.doc") {
                UIPasteboard.general.string = bridge.rawLine
                Haptics.light()
            }
            Divider()
            Button(L10n.t("Удалить", "Delete"), systemImage: "trash", role: .destructive) {
                bridgeStore.delete(bridge: bridge)
            }
        }
    }

    @ViewBuilder
    private func latencySignalBadge(for bridge: TorBridge) -> some View {
        switch bridge.lastStatus {
        case .testing:
            ProgressView().controlSize(.small)
        case .online:
            let ms = bridge.latencyMs ?? 0
            let color: Color = ms < 130 ? Color(hex: "22C55E") : (ms < 300 ? Color(hex: "F59E0B") : Color(hex: "FB923C"))
            let bars = ms < 130 ? 3 : (ms < 300 ? 2 : 1)
            VStack(alignment: .trailing, spacing: 3) {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(1...3, id: \.self) { idx in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(idx <= bars ? color : textSecondary.opacity(0.25))
                            .frame(width: 3, height: CGFloat(4 + idx * 3))
                    }
                }
                Text(L10n.t("\(ms) мс", "\(ms) ms"))
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(color)
            }
        case .offline:
            Text(L10n.t("Офф", "Off"))
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(ThemePalette.danger)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(ThemePalette.danger.opacity(0.14)))
        case .untested:
            Text("—")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(textSecondary.opacity(0.5))
        }
    }

    private func transportColor(_ t: BridgeTransport) -> Color {
        switch t {
        case .obfs4: return Color(hex: "3B82F6")
        case .webtunnel: return Color(hex: "10B981")
        case .snowflake: return Color(hex: "38BDF8")
        default: return Color(hex: "8E8E93")
        }
    }

    // MARK: - 5. Bottom Action Dock

    private var bottomActionDock: some View {
        HStack(spacing: 10) {
            Button {
                Haptics.light()
                pasteInput = ""
                showAddSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .bold))
                    Text(L10n.t("Свой мост", "Add Bridge"))
                        .font(ThemePalette.uiFont(14, weight: .semibold))
                }
                .foregroundStyle(textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12.5)
                .background {
                    LiquidGlassBackground(shape: Capsule(), tintOpacity: max(0.75, settings.glassOpacity), interactive: true)
                }
            }
            .buttonStyle(LiquidPressStyle())

            Button {
                Haptics.medium()
                settings.torMode = .bridges
                tor.connect()
                dismiss()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 14, weight: .bold))
                    Text(L10n.t("Запустить Tor", "Start Tor"))
                        .font(ThemePalette.uiFont(14, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12.5)
                .background(
                    Capsule().fill(LinearGradient(colors: [Color(hex: "22C55E"), Color(hex: "16A34A")], startPoint: .topLeading, endPoint: .bottomTrailing))
                )
            }
            .buttonStyle(LiquidPressStyle())
        }
    }

    private func primaryActionPill(title: String, symbol: String, colors: [Color], disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                Text(title)
                    .font(ThemePalette.uiFont(13.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11.5)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .opacity(disabled ? 0.55 : 0.96)
            )
        }
        .buttonStyle(LiquidPressStyle())
        .disabled(disabled)
    }

    private var addCustomBridgeSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.t("Вставьте одну или несколько строк obfs4 / webtunnel / snowflake:", "Paste one or more obfs4 / webtunnel / snowflake lines:"))
                    .font(ThemePalette.uiFont(13.5))
                    .foregroundStyle(textSecondary)
                TextEditor(text: $pasteInput)
                    .font(.system(size: 13, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 14).fill(cardBg))
                    .foregroundStyle(textPrimary)
                Button {
                    if let clip = UIPasteboard.general.string {
                        pasteInput = clip
                        Haptics.light()
                    }
                } label: {
                    Label(L10n.t("Вставить из буфера", "Paste from clipboard"), systemImage: "doc.on.clipboard")
                        .font(ThemePalette.uiFont(14, weight: .medium))
                        .foregroundStyle(settings.accentPalette.color)
                }
                Spacer()
            }
            .padding(16)
            .background(bg.ignoresSafeArea())
            .navigationTitle(L10n.t("Свои мосты", "Custom Bridges"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.t("Отмена", "Cancel")) { showAddSheet = false }.foregroundStyle(textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Добавить", "Add")) {
                        let count = bridgeStore.addCustomBridges(text: pasteInput)
                        showAddSheet = false
                        if count == 0 {
                            bridgeStore.lastStatusMessage = L10n.t("Строки мостов не распознаны", "No valid bridge lines found")
                        }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(hex: "22C55E"))
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }

    private var customFeedSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.t("Укажите прямую ссылку на raw TXT со строками мостов Tor. Оставьте пустым, чтобы использовать GitLab РФ + GitHub + Tor Moat.", "Enter a raw TXT feed URL of Tor bridges. Leave empty for GitLab RU + GitHub + Tor Moat."))
                    .font(ThemePalette.uiFont(13.5))
                    .foregroundStyle(textSecondary)
                TextField("https://example.com/bridges.txt", text: $customFeedDraft)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(cardBg))
                    .foregroundStyle(textPrimary)
                Spacer()
            }
            .padding(16)
            .background(bg.ignoresSafeArea())
            .navigationTitle(L10n.t("Источник мостов", "Bridge Feed"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.t("Отмена", "Cancel")) { showFeedURLSheet = false }.foregroundStyle(textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Сохранить", "Save")) {
                        settings.bridgeFeedURL = customFeedDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        showFeedURLSheet = false
                        Task { await bridgeStore.updateFromNetwork() }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(textPrimary)
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }
}
