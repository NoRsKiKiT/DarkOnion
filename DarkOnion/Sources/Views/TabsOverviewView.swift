import SwiftUI

struct TabsOverviewView: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var vaultAuth: VaultAuthManager
    @Environment(\.dismiss) private var dismiss

    @State private var selectedScope: TabScope = .regular
    @State private var vaultFilter: VaultFilter = .all
    @State private var vaultSort: VaultSortOrder = .recent
    @State private var selectedCollectionID: UUID?
    @State private var vaultSearch: String = ""
    @State private var showNewCollectionSheet = false
    @State private var newCollectionName = ""
    @State private var editingVaultTab: TabItem?
    @State private var confirmCloseAll = false

    private var gridColumns: [GridItem] {
        [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                // Scope Segmented Pill Switcher
                HStack(spacing: 6) {
                    scopePill(.regular, title: "Обычные", symbol: "square.on.square")
                    scopePill(.incognito, title: "Инкогнито", symbol: "eyeglasses")
                    scopePill(.vault, title: settings.effectiveVaultName, symbol: vaultAuth.isUnlocked ? "lock.open.fill" : "lock.fill")
                }
                .padding(5)
                .background(
                    Capsule().fill(ThemePalette.surface(pureOLED: settings.pureOLEDBlack))
                        .overlay(Capsule().strokeBorder(ThemePalette.hairline(), lineWidth: 0.7))
                )
                .padding(.horizontal, 16)
                .padding(.top, 6)

                if selectedScope == .vault && !vaultAuth.isUnlocked {
                    vaultLockGateView
                } else if selectedScope == .vault {
                    vaultOrganizerView
                } else {
                    standardTabsGrid(scope: selectedScope)
                }
            }
            .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
            .navigationTitle(selectedScope == .vault ? settings.effectiveVaultName : "Вкладки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("Закрыть все вкладки здесь", systemImage: "trash", role: .destructive) {
                            confirmCloseAll = true
                        }
                        if selectedScope == .vault && vaultAuth.isUnlocked {
                            Button("Удалить дубликаты", systemImage: "sparkles") {
                                store.removeDuplicateVaultTabs()
                            }
                            Button("Новая папка", systemImage: "folder.badge.plus") {
                                newCollectionName = ""
                                showNewCollectionSheet = true
                            }
                            Button("Заблокировать папку", systemImage: "lock.fill") {
                                vaultAuth.lock()
                                Haptics.light()
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        if !(selectedScope == .vault && !vaultAuth.isUnlocked) {
                            Button {
                                store.newTab(
                                    scope: selectedScope,
                                    url: nil,
                                    makeActive: true,
                                    collectionID: selectedScope == .vault ? selectedCollectionID : nil
                                )
                                dismiss()
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                        Button("Готово") { dismiss() }
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                    }
                }
            }
            .confirmationDialog("Закрыть все вкладки в этом разделе?", isPresented: $confirmCloseAll, titleVisibility: .visible) {
                Button("Закрыть все", role: .destructive) {
                    store.closeAllTabs(in: selectedScope)
                }
                Button("Отмена", role: .cancel) {}
            }
            .sheet(isPresented: $showNewCollectionSheet) {
                newCollectionSheet
            }
            .sheet(item: $editingVaultTab) { tab in
                VaultTabEditorSheet(tab: tab, store: store, settings: settings)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            selectedScope = store.activeScope
            if selectedScope == .vault && !vaultAuth.isUnlocked {
                Task { await vaultAuth.authenticate() }
            }
        }
    }

    // MARK: - Scope Pill

    private func scopePill(_ scope: TabScope, title: String, symbol: String) -> some View {
        let active = selectedScope == scope
        let count = store.tabs(for: scope).count
        return Button {
            Haptics.selection()
            withAnimation(Motion.snappy(reduced: settings.reducedMotionOverride)) {
                selectedScope = scope
            }
            if scope == .vault && !vaultAuth.isUnlocked {
                Task { await vaultAuth.authenticate() }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                if count > 0 && !(scope == .vault && !vaultAuth.isUnlocked) {
                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .opacity(0.65)
                }
            }
            .foregroundStyle(active ? .black : .white.opacity(0.78))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Capsule().fill(active ? Color.white : Color.clear))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Standard & Incognito Grid

    private func standardTabsGrid(scope: TabScope) -> some View {
        let items = store.tabs(for: scope)
        return ScrollView {
            if items.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: scope == .incognito ? "eyeglasses" : "square.on.square")
                        .font(.system(size: 40))
                        .foregroundStyle(.white.opacity(0.32))
                    Text(scope == .incognito ? "Вкладки инкогнито пусты" : "Нет открытых вкладок")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                    Button {
                        store.newTab(scope: scope, url: nil, makeActive: true)
                        dismiss()
                    } label: {
                        Text("Открыть новую вкладку")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(Color.white))
                    }
                    .buttonStyle(LiquidPressStyle())
                }
                .padding(.top, 90)
            } else {
                LazyVGrid(columns: gridColumns, spacing: 12) {
                    ForEach(items) { tab in
                        tabCard(tab, isVault: false)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
        }
    }

    // MARK: - Face ID Lock Gate

    private var vaultLockGateView: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.06))
                    .frame(width: 96, height: 96)
                    .overlay(Circle().strokeBorder(ThemePalette.hairline(), lineWidth: 1))
                Image(systemName: "faceid")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(.white)
            }

            VStack(spacing: 6) {
                Text("Папка «\(settings.effectiveVaultName)»")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                Text("Защищено \(vaultAuth.biometryLabel). Ваши комиксы, видео и вкладки скрыты.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(ThemePalette.secondaryText(highContrast: settings.highContrastText))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
            }

            if let err = vaultAuth.lastError {
                Text(err)
                    .font(.system(size: 12.5))
                    .foregroundStyle(ThemePalette.danger)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            Button {
                Task { await vaultAuth.authenticate() }
            } label: {
                Label("Открыть через \(vaultAuth.biometryLabel)", systemImage: "lock.open.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 13)
                    .background(Capsule().fill(Color.white))
            }
            .buttonStyle(LiquidPressStyle())
            Spacer()
        }
    }

    // MARK: - Vault Organizer (Optimized for 100+ Comics & Videos)

    private var vaultOrganizerView: some View {
        let filtered = store.filteredVaultTabs(
            filter: vaultFilter,
            collectionID: selectedCollectionID,
            sort: vaultSort,
            query: vaultSearch
        )
        return VStack(spacing: 10) {
            // Search + Sort + View Style toggle
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.5))
                    TextField("Поиск комиксов и видео…", text: $vaultSearch)
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !vaultSearch.isEmpty {
                        Button { vaultSearch = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.white.opacity(0.4))
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 12).fill(ThemePalette.surface(pureOLED: settings.pureOLEDBlack)))

                Menu {
                    Picker("Сортировка", selection: $vaultSort) {
                        ForEach(VaultSortOrder.allCases) { order in
                            Text(order.title).tag(order)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(RoundedRectangle(cornerRadius: 12).fill(ThemePalette.surface(pureOLED: settings.pureOLEDBlack)))
                }

                Button {
                    Haptics.selection()
                    settings.vaultViewStyle = settings.vaultViewStyle == .grid ? .list : .grid
                } label: {
                    Image(systemName: settings.vaultViewStyle == .grid ? "list.bullet" : "square.grid.2x2")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(RoundedRectangle(cornerRadius: 12).fill(ThemePalette.surface(pureOLED: settings.pureOLEDBlack)))
                }
            }
            .padding(.horizontal, 16)

            // Type Filter Chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(VaultFilter.allCases) { f in
                        let active = vaultFilter == f && selectedCollectionID == nil
                        Button {
                            Haptics.selection()
                            vaultFilter = f
                            selectedCollectionID = nil
                        } label: {
                            Text(f.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(active ? .black : .white.opacity(0.85))
                                .padding(.horizontal, 13)
                                .padding(.vertical, 6.5)
                                .background(Capsule().fill(active ? Color.white : ThemePalette.surface(pureOLED: settings.pureOLEDBlack)))
                        }
                        .buttonStyle(.plain)
                    }

                    Divider().frame(height: 18).overlay(ThemePalette.hairline())

                    ForEach(store.vaultCollections) { col in
                        let active = selectedCollectionID == col.id
                        Button {
                            Haptics.selection()
                            selectedCollectionID = active ? nil : col.id
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: col.icon)
                                    .font(.system(size: 11))
                                Text(col.name)
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .foregroundStyle(active ? .black : .white.opacity(0.88))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6.5)
                            .background(Capsule().fill(active ? Color(hex: col.colorHex) : ThemePalette.surface(pureOLED: settings.pureOLEDBlack)))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Удалить папку", systemImage: "trash", role: .destructive) {
                                if selectedCollectionID == col.id { selectedCollectionID = nil }
                                store.deleteVaultCollection(col)
                            }
                        }
                    }

                    Button {
                        newCollectionName = ""
                        showNewCollectionSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                            Text("Папка")
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .background(Capsule().strokeBorder(ThemePalette.hairline(), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
            }

            // Content: Grid or Compact List
            ScrollView {
                if filtered.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 40))
                            .foregroundStyle(.white.opacity(0.3))
                        Text("Здесь пока пусто")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                        Text("Открывайте страницы и отправляйте их сюда через меню или зажмите ссылку.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                    }
                    .padding(.top, 70)
                } else if settings.vaultViewStyle == .grid {
                    LazyVGrid(columns: gridColumns, spacing: 12) {
                        ForEach(filtered) { tab in
                            tabCard(tab, isVault: true)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(filtered) { tab in
                            vaultListRow(tab)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                }
            }
        }
    }

    // MARK: - Cards & Rows

    private func tabCard(_ tab: TabItem, isVault: Bool) -> some View {
        let isActive = tab.id == store.activeTabID
        return VStack(spacing: 0) {
            // Card header
            HStack(spacing: 6) {
                if isVault {
                    Image(systemName: tab.resolvedMediaType == .video ? "play.rectangle.fill" : "book.pages.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tab.resolvedMediaType == .video ? Color(hex: "F87171") : Color(hex: "60A5FA"))
                } else {
                    Image(systemName: tab.isOnion ? "shield.lefthalf.filled" : "globe")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tab.isOnion ? ThemePalette.online : .white.opacity(0.6))
                }
                Text(tab.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                if tab.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color(hex: "FBBF24"))
                }
                Button {
                    store.closeTab(tab)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(5)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.05))

            // Preview surface
            ZStack {
                if let snapshot = store.tabSnapshots[tab.id], !(isVault && settings.vaultBlurPreviews) {
                    Image(uiImage: snapshot)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.black.opacity(0.72)
                    VStack(spacing: 6) {
                        Image(systemName: isVault ? (tab.resolvedMediaType == .video ? "play.circle.fill" : "book.closed.fill") : "safari")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(.white.opacity(0.32))
                        Text(tab.hostDisplay)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                        if isVault && !tab.tagIDs.isEmpty {
                            HStack(spacing: 4) {
                                ForEach(store.vaultTags.filter { tab.tagIDs.contains($0.id) }.prefix(3)) { tag in
                                    Text(tag.name)
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color(hex: tag.colorHex)))
                                }
                            }
                            .padding(.horizontal, 6)
                        }
                    }
                }
            }
            .frame(height: 128)
            .clipped()
        }
        .background(ThemePalette.surface(pureOLED: settings.pureOLEDBlack))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isActive ? Color.white.opacity(0.85) : ThemePalette.hairline(), lineWidth: isActive ? 1.6 : 0.7)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture {
            store.selectTab(tab)
            dismiss()
        }
        .contextMenu {
            if isVault {
                Button(tab.isPinned ? "Открепить" : "Закрепить", systemImage: "pin") {
                    var copy = tab; copy.isPinned.toggle(); store.updateTab(copy)
                }
                Button(tab.isFavoriteInVault ? "Убрать из избранного" : "В избранное", systemImage: "star") {
                    var copy = tab; copy.isFavoriteInVault.toggle(); store.updateTab(copy)
                }
                Button("Изменить / папка / заметка", systemImage: "slider.horizontal.3") {
                    editingVaultTab = tab
                }
                Menu("Тип") {
                    ForEach(VaultMediaType.allCases) { mt in
                        Button(mt.title, systemImage: mt.systemImage) {
                            var copy = tab; copy.mediaType = mt; store.updateTab(copy)
                        }
                    }
                }
                Divider()
            } else if let url = tab.url {
                Button("Переместить в «\(settings.effectiveVaultName)»", systemImage: "lock.fill") {
                    store.moveTabToVault(url, title: tab.title)
                }
            }
            Button("Закрыть", systemImage: "xmark", role: .destructive) {
                store.closeTab(tab)
            }
        }
    }

    private func vaultListRow(_ tab: TabItem) -> some View {
        Button {
            store.selectTab(tab)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                TelegramSquircleIcon(
                    symbol: tab.resolvedMediaType == .video ? "play.fill" : "book.pages.fill",
                    colors: tab.resolvedMediaType == .video
                        ? [Color(hex: "EF4444"), Color(hex: "991B1B")]
                        : [Color(hex: "3B82F6"), Color(hex: "1E40AF")],
                    size: 34
                )
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if tab.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(Color(hex: "FBBF24"))
                        }
                        Text(tab.title)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    Text(tab.note.isEmpty ? tab.hostDisplay : "\(tab.hostDisplay) • \(tab.note)")
                        .font(.system(size: 12))
                        .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    editingVaultTab = tab
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(8)
                }
                Button {
                    store.closeTab(tab)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(8)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(ThemePalette.surface(pureOLED: settings.pureOLEDBlack))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(ThemePalette.hairline(), lineWidth: 0.6))
            )
        }
        .buttonStyle(.plain)
    }

    private var newCollectionSheet: some View {
        NavigationStack {
            VStack(spacing: 14) {
                TextField("Название папки (напр. Манга)", text: $newCollectionName)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(ThemePalette.surface(pureOLED: settings.pureOLEDBlack)))
                    .foregroundStyle(.white)
                Spacer()
            }
            .padding(16)
            .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
            .navigationTitle("Новая папка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { showNewCollectionSheet = false }.foregroundStyle(.white.opacity(0.8))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Создать") {
                        store.addVaultCollection(name: newCollectionName)
                        showNewCollectionSheet = false
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct VaultTabEditorSheet: View {
    @State var tab: TabItem
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Основное") {
                    TextField("Название", text: $tab.title)
                    TextField("Заметка (глава / таймкод)", text: $tab.note)
                    Toggle("Закрепить сверху", isOn: $tab.isPinned)
                    Toggle("Избранное", isOn: $tab.isFavoriteInVault)
                }
                Section("Тип контента") {
                    Picker("Категория", selection: $tab.mediaType) {
                        ForEach(VaultMediaType.allCases) { mt in
                            Label(mt.title, systemImage: mt.systemImage).tag(mt)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Папка") {
                    Picker("Коллекция", selection: $tab.collectionID) {
                        Text("Без папки").tag(Optional<UUID>.none)
                        ForEach(store.vaultCollections) { col in
                            Text(col.name).tag(Optional(col.id))
                        }
                    }
                }
                Section("Теги") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.vaultTags) { tag in
                                let active = tab.tagIDs.contains(tag.id)
                                Button {
                                    if active { tab.tagIDs.removeAll { $0 == tag.id } }
                                    else { tab.tagIDs.append(tag.id) }
                                } label: {
                                    Text(tag.name)
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundStyle(active ? .black : .white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(active ? Color(hex: tag.colorHex) : Color.white.opacity(0.10)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
            .navigationTitle("Редактировать")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { dismiss() }.foregroundStyle(.white.opacity(0.8))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Сохранить") {
                        store.updateTab(tab)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
