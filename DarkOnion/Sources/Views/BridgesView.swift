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

    private var filteredBridges: [TorBridge] {
        bridgeStore.bridges.filter { b in
            switch selectedFilter {
            case .all: return true
            case .custom: return b.isCustom
            default: return b.transport == selectedFilter
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Action header bar
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        actionButton(
                            title: bridgeStore.isUpdating ? "Обновление…" : "Обновить РФ",
                            symbol: "arrow.triangle.2.circlepath.circle.fill",
                            colors: [Color(hex: "0A84FF")],
                            disabled: bridgeStore.isUpdating
                        ) {
                            Task { await bridgeStore.updateFromNetwork() }
                        }
                        actionButton(
                            title: bridgeStore.isTesting ? "Тест…" : "Пинг и лучший",
                            symbol: "speedometer",
                            colors: [Color(hex: "30B866")],
                            disabled: bridgeStore.isTesting
                        ) {
                            Task {
                                await bridgeStore.testBridges(filter: selectedFilter, limit: 30, autoSelectBest: true)
                            }
                        }
                    }

                    if bridgeStore.isTesting {
                        ProgressView(value: bridgeStore.testProgress)
                            .tint(ThemePalette.online)
                            .transition(.opacity)
                    }

                    if let msg = bridgeStore.lastStatusMessage {
                        Text(msg)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    // Filter chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(BridgeTransport.allCases) { transport in
                                let active = selectedFilter == transport
                                Button {
                                    Haptics.selection()
                                    selectedFilter = transport
                                } label: {
                                    Text(transport.title)
                                        .font(ThemePalette.uiFont(13, weight: .semibold))
                                        .foregroundStyle(active ? (settings.themeMode == .light ? .white : .black) : ThemePalette.primaryText(highContrast: true).opacity(0.85))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(
                                            Capsule().fill(active ? (settings.themeMode == .light ? Color.black : Color.white) : ThemePalette.surface(mode: settings.themeMode))
                                        )
                                }
                                .buttonStyle(LiquidPressStyle())
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                List {
                    Section {
                        Button {
                            customFeedDraft = settings.bridgeFeedURL
                            showFeedURLSheet = true
                        } label: {
                            HStack(spacing: 12) {
                                TelegramSquircleIcon(symbol: "link", colors: [Color(hex: "8B5CF6"), Color(hex: "5B21B6")], size: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Свой URL автообновления")
                                        .font(ThemePalette.uiFont(15, weight: .medium))
                                        .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                                    Text(settings.bridgeFeedURL.isEmpty ? "GitLab РФ + GitHub + Tor Moat" : settings.bridgeFeedURL)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                            }
                        }
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                    }

                    Section {
                        ForEach(filteredBridges) { bridge in
                            bridgeRow(bridge)
                                .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                                .swipeActions(edge: .trailing) {
                                    Button("Удалить", role: .destructive) {
                                        bridgeStore.delete(bridge: bridge)
                                    }
                                    Button("Копия") {
                                        UIPasteboard.general.string = bridge.rawLine
                                        Haptics.light()
                                    }
                                    .tint(.blue)
                                }
                                .swipeActions(edge: .leading) {
                                    Button("Только этот") {
                                        bridgeStore.selectOnly(bridge)
                                    }
                                    .tint(ThemePalette.online)
                                }
                        }
                    } header: {
                        let allSelected = !filteredBridges.isEmpty && filteredBridges.allSatisfy(\.isSelected)
                        let selectedCount = filteredBridges.filter(\.isSelected).count
                        HStack {
                            Text("\(filteredBridges.count) мостов • Выбр.: \(selectedCount)")
                            Spacer()
                            if !filteredBridges.isEmpty {
                                Button {
                                    bridgeStore.setSelectionForAll(matching: selectedFilter, selected: !allSelected)
                                } label: {
                                    Text(allSelected ? "Снять все" : "Выбрать все")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(allSelected ? ThemePalette.secondaryText(highContrast: true) : Color(hex: "0A84FF"))
                                        .textCase(nil)
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle("Мосты и пинг")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("Выбрать все мосты", systemImage: "checkmark.circle.fill") {
                            bridgeStore.setSelectionForAll(matching: selectedFilter, selected: true)
                        }
                        Button("Снять выбор со всех", systemImage: "circle") {
                            bridgeStore.setSelectionForAll(matching: selectedFilter, selected: false)
                        }
                        Divider()
                        Button("Добавить свои мосты", systemImage: "plus.circle") {
                            pasteInput = ""
                            showAddSheet = true
                        }
                        Button("Проверить только пинг", systemImage: "antenna.radiowaves.left.and.right") {
                            Task { await bridgeStore.testBridges(filter: selectedFilter, limit: 35, autoSelectBest: false) }
                        }
                        Button("Поделиться списком", systemImage: "square.and.arrow.up") {
                            showExportSheet = true
                        }
                        Divider()
                        Button("Переподключить Tor с выбранными", systemImage: "bolt.fill") {
                            settings.torMode = .bridges
                            tor.connect()
                            dismiss()
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                }
            }
            .sheet(isPresented: $showAddSheet) {
                addCustomBridgeSheet
            }
            .sheet(isPresented: $showFeedURLSheet) {
                customFeedSheet
            }
            .sheet(isPresented: $showExportSheet) {
                ShareSheet(items: [bridgeStore.exportText()])
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }

    private func bridgeRow(_ bridge: TorBridge) -> some View {
        Button {
            bridgeStore.toggleSelection(for: bridge)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: bridge.isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(bridge.isSelected ? ThemePalette.online : ThemePalette.secondaryText(highContrast: true).opacity(0.45))

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(bridge.transport.title)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(transportColor(bridge.transport).opacity(0.26)))
                        if bridge.isCustom {
                            Text("МОЙ")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color(hex: "FBBF24")))
                        }
                        Text(bridge.shortFingerprint)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                    }
                    Text(bridge.displayAddress)
                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                        .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                statusBadge(for: bridge)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func statusBadge(for bridge: TorBridge) -> some View {
        switch bridge.lastStatus {
        case .testing:
            ProgressView().scaleEffect(0.75)
        case .online:
            let ms = bridge.latencyMs ?? 0
            let color: Color = ms < 120 ? ThemePalette.online : (ms < 300 ? ThemePalette.warning : Color(hex: "FB923C"))
            Text("\(ms) мс")
                .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
        case .offline:
            Text("Офф")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ThemePalette.danger)
        case .untested:
            Text("—")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.35))
        }
    }

    private func transportColor(_ t: BridgeTransport) -> Color {
        switch t {
        case .obfs4: return Color(hex: "3B82F6")
        case .webtunnel: return Color(hex: "10B981")
        case .snowflake: return Color(hex: "A855F7")
        default: return Color(hex: "6B7280")
        }
    }

    private func actionButton(title: String, symbol: String, colors: [Color], disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .opacity(disabled ? 0.55 : 0.95)
            )
        }
        .buttonStyle(LiquidPressStyle())
        .disabled(disabled)
    }

    private var addCustomBridgeSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Вставьте одну или несколько строк obfs4 / webtunnel / snowflake:")
                    .font(ThemePalette.uiFont(13.5))
                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                TextEditor(text: $pasteInput)
                    .font(.system(size: 13, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 14).fill(ThemePalette.surface(mode: settings.themeMode)))
                    .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                Button {
                    if let clip = UIPasteboard.general.string {
                        pasteInput = clip
                        Haptics.light()
                    }
                } label: {
                    Label("Вставить из буфера", systemImage: "doc.on.clipboard")
                        .font(ThemePalette.uiFont(14, weight: .medium))
                        .foregroundStyle(ThemePalette.primaryText(highContrast: true).opacity(0.9))
                }
                Spacer()
            }
            .padding(16)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle("Свои мосты")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { showAddSheet = false }.foregroundStyle(ThemePalette.primaryText(highContrast: true).opacity(0.8))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Добавить") {
                        let count = bridgeStore.addCustomBridges(text: pasteInput)
                        showAddSheet = false
                        if count == 0 {
                            bridgeStore.lastStatusMessage = "Строки мостов не распознаны"
                        }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(ThemePalette.online)
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }

    private var customFeedSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Укажите прямую ссылку на raw TXT со строками мостов Tor. Оставьте пустым, чтобы использовать GitLab РФ + GitHub + Tor Moat.")
                    .font(ThemePalette.uiFont(13.5))
                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                TextField("https://example.com/bridges.txt", text: $customFeedDraft)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(ThemePalette.surface(mode: settings.themeMode)))
                    .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                Spacer()
            }
            .padding(16)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle("Источник мостов")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { showFeedURLSheet = false }.foregroundStyle(ThemePalette.primaryText(highContrast: true).opacity(0.8))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Сохранить") {
                        settings.bridgeFeedURL = customFeedDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        showFeedURLSheet = false
                        Task { await bridgeStore.updateFromNetwork() }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }
}
