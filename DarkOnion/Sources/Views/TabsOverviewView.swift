import SwiftUI
import UniformTypeIdentifiers

struct TabsOverviewView: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var vaultAuth: VaultAuthManager
    @Environment(\.dismiss) private var dismiss

    @State private var selectedScope: TabScope = .regular
    @State private var vaultSearch: String = ""
    @State private var showSearchField = false
    @State private var confirmCloseAll = false
    @State private var draggingTabID: UUID?
    @State private var tagPickerTab: TabItem?
    @State private var customTagName = ""
    @State private var isCardSwiping = false
    @Namespace private var scopeNamespace

    private var isLight: Bool { settings.themeMode == .light }
    private var primary: Color { ThemePalette.primaryText(highContrast: true) }
    private var secondary: Color { ThemePalette.secondaryText(highContrast: true) }
    private var bg: Color { ThemePalette.background(mode: settings.themeMode) }
    private var surface: Color { ThemePalette.surface(mode: settings.themeMode) }

    private var gridColumns: [GridItem] {
        [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]
    }

    private var visibleTabs: [TabItem] {
        let base = store.tabs(for: selectedScope)
        let q = vaultSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        let matchedTagIDs = Set(store.vaultTags.filter { $0.name.lowercased().contains(q) }.map(\.id))
        return base.filter { tab in
            tab.title.lowercased().contains(q) ||
            (tab.urlString?.lowercased().contains(q) ?? false) ||
            (!matchedTagIDs.isEmpty && tab.tagIDs.contains { matchedTagIDs.contains($0) })
        }
    }

    private func scopeTitle(_ scope: TabScope) -> String {
        switch scope {
        case .regular: return L10n.t("Обычные", "Tabs")
        case .incognito: return L10n.t("Инкогнито", "Private")
        case .vault: return settings.effectiveVaultName
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            bg.ignoresSafeArea()
                .contentShape(Rectangle())
                .simultaneousGesture(emptySpaceScopeSwipeGesture)

            VStack(spacing: 12) {
                // Clean Safari Top Header
                headerBar
                    .padding(.horizontal, 18)
                    .padding(.top, 14)

                // Larger Safari Tab Groups Switcher (Обычные | Инкогнито | porno)
                groupSwitcherBar
                    .padding(.horizontal, 14)

                if showSearchField && !(selectedScope == .vault && !vaultAuth.isUnlocked) {
                    searchFieldBar
                        .padding(.horizontal, 16)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                // Content Area
                if selectedScope == .vault && !vaultAuth.isUnlocked {
                    vaultLockGateView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .simultaneousGesture(emptySpaceScopeSwipeGesture)
                } else {
                    tabsScrollArea
                }
            }

            // Floating Safari-style Bottom Dock ([+] | [🔍] | [✓])
            floatingBottomDock
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
        }
        .preferredColorScheme(ThemePalette.colorScheme)
        .confirmationDialog(
            L10n.t("Закрыть все вкладки в этой группе?", "Close all tabs in this group?"),
            isPresented: $confirmCloseAll,
            titleVisibility: .visible
        ) {
            Button(L10n.t("Закрыть все", "Close All"), role: .destructive) {
                store.closeAllTabs(in: selectedScope)
            }
            Button(L10n.t("Отмена", "Cancel"), role: .cancel) {}
        }
        .sheet(item: $tagPickerTab) { tab in
            VaultTagPickerSheet(tab: tab, store: store, settings: settings, customTagName: $customTagName)
                .presentationDetents([.fraction(0.42), .medium])
        }
        .onAppear {
            selectedScope = store.activeScope
            if selectedScope == .vault && !vaultAuth.isUnlocked {
                Task { await vaultAuth.authenticate() }
            }
        }
        .onDisappear {
            // Auto-lock porno immediately whenever user leaves it or dismisses back to regular/incognito
            if store.activeScope != .vault {
                vaultAuth.lock()
            }
        }
    }

    // MARK: - Top Header

    private var headerBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(selectedScope == .vault && !vaultAuth.isUnlocked ? settings.neutralVaultLabel : scopeTitle(selectedScope))
                    .font(ThemePalette.uiFont(26, weight: .bold))
                    .foregroundStyle(primary)
                let count = (selectedScope == .vault && !vaultAuth.isUnlocked) ? 0 : visibleTabs.count
                if !(selectedScope == .vault && !vaultAuth.isUnlocked) {
                    Text(L10n.t("\(count) вкл.", "\(count) tabs"))
                        .font(ThemePalette.uiFont(12.5, weight: .medium))
                        .foregroundStyle(secondary)
                } else {
                    Text(L10n.t("Защищено \(vaultAuth.biometryLabel)", "Locked with \(vaultAuth.biometryLabel)"))
                        .font(ThemePalette.uiFont(12.5, weight: .medium))
                        .foregroundStyle(secondary)
                }
            }

            Spacer()

            HStack(spacing: 10) {
                if !(selectedScope == .vault && !vaultAuth.isUnlocked) {
                    Button {
                        Haptics.selection()
                        withAnimation(Motion.snappy()) { showSearchField.toggle() }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(primary)
                            .frame(width: 38, height: 38)
                            .background(LiquidGlassBackground(shape: Circle(), tintOpacity: settings.glassOpacity * 0.85, interactive: true))
                    }
                    .buttonStyle(LiquidPressStyle())
                }

                Menu {
                    Button(L10n.t("Закрыть все вкладки здесь", "Close All Tabs Here"), systemImage: "trash", role: .destructive) {
                        confirmCloseAll = true
                    }
                    if selectedScope == .vault && vaultAuth.isUnlocked {
                        Button(L10n.t("Удалить дубликаты", "Remove Duplicates"), systemImage: "sparkles") {
                            store.removeDuplicateVaultTabs()
                        }
                        Divider()
                        Button(L10n.t("Заблокировать сейчас", "Lock Now"), systemImage: "lock.fill") {
                            vaultAuth.lock()
                            Haptics.light()
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(primary)
                        .frame(width: 38, height: 38)
                        .background(LiquidGlassBackground(shape: Circle(), tintOpacity: settings.glassOpacity * 0.85, interactive: true))
                }
            }
        }
    }

    // MARK: - Safari Tab Groups Switcher (Compact, Slightly Larger, Smooth Sliding Capsule)

    private var groupSwitcherBar: some View {
        HStack(spacing: 4) {
            scopePill(.regular, label: L10n.t("Обычные", "Tabs"), symbol: "square.on.square")
            scopePill(.incognito, label: L10n.t("Инкогнито", "Private"), symbol: "eyeglasses")
            scopePill(.vault, label: settings.effectiveVaultName, symbol: vaultAuth.isUnlocked ? "lock.open.fill" : "lock.fill")
        }
        .padding(3.5)
        .frame(height: 45)
        .background(
            Capsule()
                .fill(surface)
                .overlay(Capsule().strokeBorder(ThemePalette.hairline(), lineWidth: 0.7))
        )
    }

    private func scopePill(_ scope: TabScope, label: String, symbol: String) -> some View {
        let active = selectedScope == scope
        return Button {
            switchScope(to: scope)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(label)
                    .font(ThemePalette.uiFont(12.8, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
            }
            .foregroundStyle(active ? (isLight ? .white : .black) : primary.opacity(0.82))
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background {
                if active {
                    Capsule()
                        .fill(isLight ? Color.black : Color.white)
                        .matchedGeometryEffect(id: "scopeActivePill", in: scopeNamespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func switchScope(to target: TabScope) {
        guard target != selectedScope else { return }
        Haptics.selection()
        // Auto-lock immediately when leaving porno!
        if selectedScope == .vault && target != .vault {
            vaultAuth.lock()
        }
        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.28)) {
            selectedScope = target
            vaultSearch = ""
            showSearchField = false
        }
        if target == .vault && !vaultAuth.isUnlocked {
            Task { await vaultAuth.authenticate() }
        }
    }

    private var emptySpaceScopeSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 30, coordinateSpace: .global)
            .onEnded { v in
                guard !isCardSwiping, draggingTabID == nil else { return }
                let dx = v.translation.width
                let dy = v.translation.height
                guard abs(dx) > 55, abs(dx) > abs(dy) * 1.25 else { return }
                let order: [TabScope] = [.regular, .incognito, .vault]
                guard let idx = order.firstIndex(of: selectedScope) else { return }
                if dx < 0 && idx < order.count - 1 {
                    switchScope(to: order[idx + 1])
                } else if dx > 0 && idx > 0 {
                    switchScope(to: order[idx - 1])
                }
            }
    }

    private var searchFieldBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(secondary)
            TextField(L10n.t("Поиск по вкладкам или тегам…", "Search tabs or tags…"), text: $vaultSearch)
                .font(ThemePalette.uiFont(14))
                .foregroundStyle(primary)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !vaultSearch.isEmpty {
                Button { vaultSearch = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(secondary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(surface).overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(ThemePalette.hairline(), lineWidth: 0.7)))
    }

    // MARK: - Grid Scroll Area

    private var tabsScrollArea: some View {
        ScrollView(showsIndicators: false) {
            if visibleTabs.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: selectedScope == .incognito ? "eyeglasses" : (selectedScope == .vault ? "lock.open" : "square.on.square"))
                        .font(.system(size: 42, weight: .light))
                        .foregroundStyle(secondary.opacity(0.6))
                    Text(L10n.t("Вкладок пока нет", "No open tabs"))
                        .font(ThemePalette.uiFont(17, weight: .semibold))
                        .foregroundStyle(primary)
                    Text(L10n.t("Нажмите +, чтобы открыть ссылку или выполнить поиск.", "Tap + to open a link or search."))
                        .font(ThemePalette.uiFont(13))
                        .foregroundStyle(secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
                .frame(maxWidth: .infinity, minHeight: 420)
                .padding(.top, 40)
                .padding(.bottom, 140)
                .contentShape(Rectangle())
            } else {
                LazyVGrid(columns: gridColumns, spacing: 18) {
                    ForEach(visibleTabs) { tab in
                        SafariTabCard(
                            tab: tab,
                            isVault: selectedScope == .vault,
                            isActive: tab.id == store.activeTabID,
                            store: store,
                            settings: settings,
                            isLight: isLight,
                            isAnyCardSwiping: $isCardSwiping,
                            onSelect: {
                                store.selectTab(tab)
                                if tab.scope != .vault {
                                    vaultAuth.lock()
                                }
                                dismiss()
                            },
                            onOpenTags: {
                                customTagName = ""
                                tagPickerTab = tab
                            }
                        )
                        .onDrag {
                            draggingTabID = tab.id
                            return NSItemProvider(object: tab.id.uuidString as NSString)
                        }
                        .onDrop(
                            of: [UTType.text],
                            delegate: TabDropDelegate(
                                targetTab: tab,
                                scope: selectedScope,
                                draggingTabID: $draggingTabID,
                                store: store
                            )
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 118) // generous clearance above floating glass dock
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(emptySpaceScopeSwipeGesture)
    }

    // MARK: - Face ID Gate

    private var vaultLockGateView: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(surface)
                    .frame(width: 96, height: 96)
                    .overlay(Circle().strokeBorder(ThemePalette.hairline(), lineWidth: 0.9))
                Image(systemName: "faceid")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(primary)
            }
            VStack(spacing: 6) {
                Text(settings.neutralVaultLabel)
                    .font(ThemePalette.uiFont(22, weight: .bold))
                    .foregroundStyle(primary)
                Text(L10n.t("Закрытая группа вкладок защищена \(vaultAuth.biometryLabel).", "This tab group is protected by \(vaultAuth.biometryLabel)."))
                    .font(ThemePalette.uiFont(13.5))
                    .foregroundStyle(secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
            }
            if let err = vaultAuth.lastError {
                Text(err)
                    .font(ThemePalette.uiFont(12.5))
                    .foregroundStyle(ThemePalette.danger)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }
            Button {
                Task { await vaultAuth.authenticate() }
            } label: {
                Label(L10n.t("Открыть через \(vaultAuth.biometryLabel)", "Unlock with \(vaultAuth.biometryLabel)"), systemImage: "lock.open.fill")
                    .font(ThemePalette.uiFont(15, weight: .semibold))
                    .foregroundStyle(isLight ? .white : .black)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 13)
                    .background(Capsule().fill(isLight ? Color.black : Color.white))
            }
            .buttonStyle(LiquidPressStyle())
        }
        .padding(.bottom, 70)
    }

    // MARK: - Floating Safari Bottom Dock

    private var floatingBottomDock: some View {
        HStack {
            // Left: New Tab (+) — inside porno immediately opens clean page with focused search/address bar!
            Button {
                guard !(selectedScope == .vault && !vaultAuth.isUnlocked) else {
                    Task { await vaultAuth.authenticate() }
                    return
                }
                Haptics.light()
                store.newTab(scope: selectedScope, url: nil, makeActive: true)
                store.addressInput = ""
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                    withAnimation(Motion.spring(reduced: settings.reducedMotionOverride)) {
                        store.isEditingAddress = true
                    }
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(primary)
                    .frame(width: 50, height: 50)
                    .background(LiquidGlassBackground(shape: Circle(), tintOpacity: settings.glassOpacity, interactive: true))
            }
            .buttonStyle(LiquidPressStyle())

            Spacer()

            // Center compact scope indicator pill (swipe-friendly)
            Button {
                if selectedScope == .vault && vaultAuth.isUnlocked {
                    Haptics.light()
                    withAnimation(Motion.snappy()) { showSearchField.toggle() }
                } else {
                    Haptics.light()
                    dismiss()
                    store.showTabSearch = true
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(L10n.t("Поиск вкладок", "Search"))
                        .font(ThemePalette.uiFont(13.5, weight: .medium))
                }
                .foregroundStyle(primary.opacity(0.9))
                .padding(.horizontal, 18)
                .frame(height: 46)
                .background(LiquidGlassBackground(shape: Capsule(), tintOpacity: settings.glassOpacity, interactive: true))
            }
            .buttonStyle(LiquidPressStyle())

            Spacer()

            // Right: Done (✓)
            Button {
                Haptics.medium()
                if store.activeScope != .vault {
                    vaultAuth.lock()
                }
                dismiss()
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(isLight ? .white : .black)
                    .frame(width: 50, height: 50)
                    .background(Circle().fill(isLight ? Color.black : Color.white))
            }
            .buttonStyle(LiquidPressStyle())
        }
    }
}

// MARK: - Safari Variant-A Card (Real Preview + Corner × + Smooth Both-Way Swipe Close + Inline Tag Under Link)

private struct SafariTabCard: View {
    let tab: TabItem
    let isVault: Bool
    let isActive: Bool
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    let isLight: Bool
    @Binding var isAnyCardSwiping: Bool
    let onSelect: () -> Void
    let onOpenTags: () -> Void

    @State private var dragOffsetX: CGFloat = 0
    @State private var isClosing = false
    @State private var lockedAxis: Axis?

    private var primary: Color { ThemePalette.primaryText(highContrast: true) }
    private var secondary: Color { ThemePalette.secondaryText(highContrast: true) }
    private var surface: Color { ThemePalette.surface(mode: settings.themeMode) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Tall Safari Preview Card
            ZStack(alignment: .topTrailing) {
                Group {
                    if let snapshot = store.tabSnapshots[tab.id], !(isVault && settings.vaultBlurPreviews) {
                        Image(uiImage: snapshot)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            LinearGradient(
                                colors: isLight
                                    ? [Color(hex: "E5E7EB"), Color(hex: "D1D5DB")]
                                    : [Color(hex: "1C1C24"), Color(hex: "0C0C10")],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            VStack(spacing: 8) {
                                Image(systemName: tab.isOnion ? "shield.lefthalf.filled" : (tab.url == nil ? "magnifyingglass" : "globe"))
                                    .font(.system(size: 30, weight: .light))
                                    .foregroundStyle(tab.isOnion ? ThemePalette.online.opacity(0.85) : primary.opacity(0.32))
                                Text(tab.url == nil ? L10n.t("Новая вкладка", "New Tab") : tab.hostDisplay)
                                    .font(ThemePalette.uiFont(11, weight: .medium))
                                    .foregroundStyle(secondary)
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                            }
                        }
                    }
                }
                .frame(height: 174)
                .frame(maxWidth: .infinity)
                .clipped()

                // Pin indicator (top-left)
                if tab.isPinned {
                    HStack {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color(hex: "FBBF24"))
                            .padding(6)
                            .background(Circle().fill(Color.black.opacity(0.58)))
                        Spacer()
                    }
                    .padding(8)
                }

                // Corner Close Button (×)
                Button {
                    guard !tab.isPinned else {
                        Haptics.warning()
                        return
                    }
                    withAnimation(Motion.snappy()) {
                        store.closeTab(tab)
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.black.opacity(0.62)))
                }
                .padding(8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        isActive ? settings.accentPalette.color : ThemePalette.hairline(),
                        lineWidth: isActive ? 2.2 : 0.7
                    )
            )
            .shadow(color: .black.opacity(isLight ? 0.10 : 0.35), radius: 8, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .onTapGesture {
                guard !isClosing && abs(dragOffsetX) < 8 else { return }
                onSelect()
            }

            // Title + Link/Domain
            VStack(alignment: .leading, spacing: 1.5) {
                Text(tab.title)
                    .font(ThemePalette.uiFont(12.5, weight: .semibold))
                    .foregroundStyle(primary)
                    .lineLimit(1)
                Text(tab.url == nil ? L10n.t("Поиск или ссылка", "Search or URL") : tab.hostDisplay)
                    .font(ThemePalette.uiFont(11))
                    .foregroundStyle(secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)

            // Inline Tags Directly Under the Link inside porno
            if isVault {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(store.vaultTags.filter { tab.tagIDs.contains($0.id) }) { tag in
                            Button { onOpenTags() } label: {
                                Text(tag.name)
                                    .font(ThemePalette.uiFont(10, weight: .bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(Capsule().fill(Color(hex: tag.colorHex)))
                            }
                            .buttonStyle(.plain)
                        }
                        Button { onOpenTags() } label: {
                            HStack(spacing: 2) {
                                Image(systemName: "plus").font(.system(size: 8.5, weight: .bold))
                                if tab.tagIDs.isEmpty {
                                    Text(L10n.t("Тег", "Tag")).font(ThemePalette.uiFont(10, weight: .semibold))
                                }
                            }
                            .foregroundStyle(secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(surface).overlay(Capsule().strokeBorder(ThemePalette.hairline(), lineWidth: 0.7)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 1)
            }
        }
        .offset(x: dragOffsetX)
        .opacity(isClosing ? 0 : max(0.22, 1.0 - abs(dragOffsetX) / 220.0))
        .simultaneousGesture(
            DragGesture(minimumDistance: 14, coordinateSpace: .global)
                .onChanged { v in
                    guard !isClosing else { return }
                    let dx = v.translation.width
                    let dy = v.translation.height
                    if lockedAxis == nil {
                        if abs(dx) > 10 || abs(dy) > 10 {
                            lockedAxis = (abs(dx) > abs(dy) * 1.1) ? .horizontal : .vertical
                        }
                    }
                    guard lockedAxis == .horizontal else { return }
                    isAnyCardSwiping = true
                    dragOffsetX = tab.isPinned ? dx * 0.18 : dx
                }
                .onEnded { v in
                    let wasHorizontal = (lockedAxis == .horizontal)
                    lockedAxis = nil
                    guard wasHorizontal, !isClosing else {
                        isAnyCardSwiping = false
                        return
                    }
                    let dx = v.translation.width
                    let pred = v.predictedEndTranslation.width
                    if tab.isPinned {
                        if abs(dx) > 40 { Haptics.warning() }
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.7)) { dragOffsetX = 0 }
                    } else if abs(dx) > 68 || abs(pred) > 125 {
                        isClosing = true
                        let direction: CGFloat = (abs(pred) > abs(dx) ? pred : dx) >= 0 ? 1 : -1
                        Haptics.soft()
                        withAnimation(.easeOut(duration: 0.18)) {
                            dragOffsetX = direction * 290
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                            isAnyCardSwiping = false
                            store.closeTab(tab)
                        }
                        return
                    } else {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { dragOffsetX = 0 }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        isAnyCardSwiping = false
                    }
                }
        )
        .contextMenu {
            Button(tab.isPinned ? L10n.t("Открепить", "Unpin") : L10n.t("Закрепить (защита от свайпа)", "Pin (Swipe Lock)"), systemImage: "pin") {
                var copy = tab; copy.isPinned.toggle(); store.updateTab(copy)
            }
            if isVault {
                Button(L10n.t("Теги", "Tags"), systemImage: "tag") { onOpenTags() }
            } else if let url = tab.url {
                Button(L10n.t("В приватную папку", "Move to Private Folder"), systemImage: "lock.fill") {
                    store.moveTabToVault(url, title: tab.title)
                }
            }
            if !tab.isPinned {
                Divider()
                Button(L10n.t("Закрыть", "Close"), systemImage: "xmark", role: .destructive) {
                    store.closeTab(tab)
                }
            }
        }
    }
}

// MARK: - Drag & Drop Reorder Delegate

private struct TabDropDelegate: DropDelegate {
    let targetTab: TabItem
    let scope: TabScope
    @Binding var draggingTabID: UUID?
    let store: BrowserStore

    func dropEntered(info: DropInfo) {
        guard let fromID = draggingTabID, fromID != targetTab.id else { return }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
            store.moveTab(fromID: fromID, toID: targetTab.id, in: scope)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingTabID = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}

// MARK: - Compact Inline Tag Picker Sheet

private struct VaultTagPickerSheet: View {
    let tab: TabItem
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    @Binding var customTagName: String
    @Environment(\.dismiss) private var dismiss

    private let palette = ["60A5FA", "F87171", "34D399", "FBBF24", "C084FC", "FB923C"]
    @State private var selectedHex = "60A5FA"

    private var liveTab: TabItem {
        store.tabs.first(where: { $0.id == tab.id }) ?? tab
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(liveTab.title)
                    .font(ThemePalette.uiFont(14, weight: .semibold))
                    .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                    .lineLimit(1)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.vaultTags) { tag in
                            let active = liveTab.tagIDs.contains(tag.id)
                            Button {
                                store.toggleTag(tag.id, on: tab.id)
                            } label: {
                                Text(tag.name)
                                    .font(ThemePalette.uiFont(13, weight: .bold))
                                    .foregroundStyle(active ? .black : ThemePalette.primaryText(highContrast: true))
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(active ? Color(hex: tag.colorHex) : ThemePalette.surface(mode: settings.themeMode)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.t("Новый тег", "New Tag"))
                        .font(ThemePalette.uiFont(12, weight: .semibold))
                        .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                    HStack(spacing: 8) {
                        TextField(L10n.t("Например: Любимое", "e.g. Watch later"), text: $customTagName)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 11).fill(ThemePalette.surface(mode: settings.themeMode)))
                            .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                        Button(L10n.t("Добавить", "Add")) {
                            store.addVaultTag(name: customTagName, colorHex: selectedHex)
                            if let added = store.vaultTags.last {
                                store.toggleTag(added.id, on: tab.id)
                            }
                            customTagName = ""
                        }
                        .font(ThemePalette.uiFont(13.5, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 11).fill(Color(hex: selectedHex)))
                        .disabled(customTagName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    HStack(spacing: 10) {
                        ForEach(palette, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 24, height: 24)
                                .overlay(Circle().strokeBorder(.white, lineWidth: selectedHex == hex ? 2.2 : 0))
                                .onTapGesture { selectedHex = hex }
                        }
                    }
                }
                Spacer()
            }
            .padding(18)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle(L10n.t("Теги вкладки", "Tab Tags"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }
}
