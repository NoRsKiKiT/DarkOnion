import SwiftUI
import UIKit
import QuickLook

// MARK: - Address Editor Overlay (Instant Suggestions, Search Engines, Paste & Go, QR, Voice)

struct AddressEditorOverlay: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    let onVoiceTap: () -> Void

    private var matchedHistory: [HistoryEntry] {
        let q = store.addressInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return Array(store.history.prefix(4)) }
        return Array(store.history.filter {
            $0.title.lowercased().contains(q) || $0.urlString.lowercased().contains(q)
        }.prefix(5))
    }

    var body: some View {
        let isLight = settings.themeMode == .light
        let primary = ThemePalette.primaryText(highContrast: true)
        let secondary = ThemePalette.secondaryText(highContrast: true)
        return ZStack {
            Color.black.opacity(isLight ? 0.35 : 0.80)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(Motion.snappy()) {
                        store.isEditingAddress = false
                    }
                }

            VStack(spacing: 12) {
                // Input field capsule
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(secondary)
                    SelectableAddressTextField(
                        text: $store.addressInput,
                        placeholder: L10n.t("Поиск, Google или .onion", "Search, Google or .onion"),
                        textColor: isLight ? .black : .white,
                        placeholderColor: isLight ? UIColor.darkGray : UIColor.lightGray,
                        font: UIFont.systemFont(ofSize: settings.scaledUIFontSize(16)),
                        onSubmit: { store.openInput(store.addressInput) }
                    )
                    .frame(height: 24)
                    if !store.addressInput.isEmpty {
                        Button { store.addressInput = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(secondary)
                        }
                    }
                    Button {
                        store.isEditingAddress = false
                        store.showQRScanner = true
                    } label: {
                        Image(systemName: "qrcode.viewfinder")
                            .foregroundStyle(primary.opacity(0.85))
                    }
                    Button {
                        store.isEditingAddress = false
                        onVoiceTap()
                    } label: {
                        Image(systemName: "mic")
                            .foregroundStyle(primary.opacity(0.85))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background {
                    LiquidGlassBackground(shape: RoundedRectangle(cornerRadius: 18, style: .continuous), tintOpacity: max(0.75, settings.glassOpacity), interactive: false)
                }

                // Quick Search Engine Chips (including Google + Tor engines)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SearchEngine.allCases) { engine in
                            Button {
                                Haptics.selection()
                                let q = store.addressInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                if q.isEmpty {
                                    store.openInput(engine.homeURL.absoluteString)
                                } else {
                                    store.openInput(engine.searchURL(for: q).absoluteString)
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    if engine.isOnion {
                                        Circle().fill(ThemePalette.online).frame(width: 5, height: 5)
                                    }
                                    Text(engine.title)
                                        .font(ThemePalette.uiFont(12.5, weight: .semibold))
                                        .foregroundStyle(primary)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(ThemePalette.surface(mode: settings.themeMode)).overlay(Capsule().strokeBorder(ThemePalette.hairline(), lineWidth: 0.6)))
                            }
                            .buttonStyle(LiquidPressStyle())
                        }
                    }
                }

                // Quick Browser Actions (New Tab, Close Tab, Clear Cache — zero clipboard access!)
                HStack(spacing: 8) {
                    addressQuickChip(L10n.t("Новая вкладка", "New Tab"), "plus.square") {
                        store.isEditingAddress = false
                        store.newTab(scope: store.activeScope, url: nil, makeActive: true)
                    }
                    if store.activeTab != nil {
                        addressQuickChip(L10n.t("Закрыть вкладку", "Close Tab"), "xmark.square") {
                            store.isEditingAddress = false
                            if let active = store.activeTab {
                                store.closeTab(active)
                            }
                        }
                    }
                    addressQuickChip(L10n.t("Очистить кэш", "Clear Cache"), "trash") {
                        store.isEditingAddress = false
                        store.clearCacheCommand?()
                        store.showToast(L10n.t("Кэш очищен", "Cache cleared"), symbol: "sparkles", style: .success)
                    }
                }

                // Matched history suggestions
                if !matchedHistory.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(matchedHistory.enumerated()), id: \.element.id) { idx, entry in
                            Button {
                                store.openInput(entry.urlString)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "clock")
                                        .font(.system(size: 13))
                                        .foregroundStyle(secondary)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(entry.title).font(.system(size: 14, weight: .medium)).foregroundStyle(primary).lineLimit(1)
                                        Text(entry.urlString).font(.system(size: 11.5)).foregroundStyle(secondary).lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                            if idx < matchedHistory.count - 1 {
                                Divider().overlay(ThemePalette.hairline()).padding(.leading, 36)
                            }
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 14).fill(ThemePalette.surface(mode: settings.themeMode)))
                }

                Button(L10n.t("Отмена", "Cancel")) {
                    withAnimation(Motion.snappy()) { store.isEditingAddress = false }
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.88))
                .padding(.top, 4)

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
        }
    }

    private func addressQuickChip(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.light()
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(ThemePalette.uiFont(11.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(ThemePalette.primaryText(highContrast: true).opacity(0.9))
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(ThemePalette.surface(mode: settings.themeMode))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(ThemePalette.hairline(), lineWidth: 0.6))
            )
        }
        .buttonStyle(LiquidPressStyle())
    }
}

// MARK: - Add / Edit Favorite Sheet

struct AddFavoriteSheet: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var urlText = ""
    @State private var selectedSymbol = "globe"
    @State private var selectedHex = "3B82F6"

    private let symbols = ["globe", "flame.fill", "book.pages.fill", "play.rectangle.fill", "shield.fill", "star.fill", "bolt.fill", "newspaper.fill"]
    private let colors = ["3B82F6", "10B981", "8B5CF6", "EF4444", "F59E0B", "EC4899", "64748B", "14B8A6"]

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.t("Сайт", "Site")) {
                    TextField(L10n.t("Название", "Title"), text: $title)
                    TextField(L10n.t("https:// или .onion", "https:// or .onion"), text: $urlText)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Section(L10n.t("Иконка", "Icon")) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                        ForEach(symbols, id: \.self) { sym in
                            Button {
                                selectedSymbol = sym
                                Haptics.selection()
                            } label: {
                                TelegramSquircleIcon(symbol: sym, colors: [Color(hex: selectedHex), Color(hex: selectedHex).opacity(0.55)], size: 42)
                                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(selectedSymbol == sym ? ThemePalette.primaryText(highContrast: true) : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)

                    HStack(spacing: 10) {
                        ForEach(colors, id: \.self) { hex in
                            Button {
                                selectedHex = hex
                                Haptics.selection()
                            } label: {
                                Circle().fill(Color(hex: hex))
                                    .frame(width: 26, height: 26)
                                    .overlay(Circle().strokeBorder(selectedHex == hex ? ThemePalette.primaryText(highContrast: true) : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle(store.editingFavorite == nil ? L10n.t("Добавить сайт", "Add Site") : L10n.t("Изменить", "Edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.t("Отмена", "Cancel")) { dismiss() }
                        .foregroundStyle(ThemePalette.primaryText(highContrast: true).opacity(0.85))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Сохранить", "Save")) {
                        if var existing = store.editingFavorite {
                            existing.title = title.isEmpty ? existing.title : title
                            existing.urlString = BrowserStore.normalizeURLString(urlText)
                            existing.iconSymbol = selectedSymbol
                            existing.accentHex = selectedHex
                            store.updateFavorite(existing)
                        } else {
                            store.addFavorite(title: title, urlString: urlText, symbol: selectedSymbol, accentHex: selectedHex)
                        }
                        store.editingFavorite = nil
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                    .disabled(urlText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let existing = store.editingFavorite {
                    title = existing.title
                    urlText = existing.urlString
                    selectedSymbol = existing.iconSymbol
                    selectedHex = existing.accentHex
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }
}

// MARK: - Page Actions Menu Sheet

struct PageMenuSheet: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var showShare = false

    var body: some View {
        NavigationStack {
            List {
                // 1:1 Safari Quick Action Row
                Section {
                    HStack(spacing: 10) {
                        safariQuickBtn(L10n.t("Поделиться", "Share"), "square.and.arrow.up") {
                            showShare = true
                        }
                        safariQuickBtn(L10n.t("Закладка", "Bookmark"), "bookmark") {
                            if let tab = store.activeTab, let url = tab.url {
                                store.addFavorite(title: tab.title, urlString: url.absoluteString)
                            }
                            dismiss()
                        }
                        safariQuickBtn(L10n.t("Обновить", "Reload"), "arrow.clockwise") {
                            store.reloadCommand?()
                            dismiss()
                        }
                        safariQuickBtn(L10n.t("В приват.", "Private"), "lock.fill") {
                            store.sendActiveTabToVault()
                            dismiss()
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                // Compact Safari-style Essential Rows
                Section {
                    safariRow(L10n.t("Найти на странице", "Find on Page"), "text.magnifyingglass") {
                        dismiss()
                        withAnimation(Motion.snappy()) { store.showFindInPage = true }
                    }
                    safariRow(L10n.t("Режим чтения", "Show Reader"), "doc.plaintext") {
                        dismiss()
                        store.extractReaderCommand? { title, blocks in
                            store.readerTitle = title
                            store.readerBlocks = blocks
                            store.showReaderMode = true
                        }
                    }
                    safariRow((store.activeTab?.desktopMode ?? false)
                              ? L10n.t("Мобильная версия", "Request Mobile Website")
                              : L10n.t("Версия для ПК", "Request Desktop Website"),
                              (store.activeTab?.desktopMode ?? false) ? "iphone" : "desktopcomputer") {
                        store.toggleDesktopModeForActiveTab()
                        dismiss()
                    }
                    safariRow(L10n.t("Настройки веб-сайта", "Website Settings"), "gearshape") {
                        dismiss()
                        store.showPerSiteSheet = true
                    }
                    safariRow(L10n.t("Перевести текст на фото", "Translate Photo Text"), "text.viewfinder") {
                        dismiss()
                        store.extractImagesForOCRCommand? { urls in
                            guard let first = urls.first else {
                                store.ocrImage = nil
                                store.ocrBlocks = []
                                store.ocrExtractedText = L10n.t("Фото на странице не найдены.", "No images found on page.")
                                store.showOCRTranslator = true
                                return
                            }
                            Task {
                                if let data = await ImageOCRService.downloadImageData(from: first, usingTor: tor.phase.isConnected),
                                   let img = UIImage(data: data) {
                                    let blocks = await ImageOCRService.recognizeBlocks(from: img)
                                    let txt = blocks.map(\.text).joined(separator: "\n")
                                    await MainActor.run {
                                        store.ocrImage = img
                                        store.ocrBlocks = blocks
                                        store.ocrExtractedText = txt.isEmpty ? L10n.t("Текст на изображении не найден.", "No text found on image.") : txt
                                        store.showOCRTranslator = true
                                    }
                                } else {
                                    await MainActor.run {
                                        store.showToast(L10n.t("Не удалось загрузить фото", "Failed to load image"), symbol: "exclamationmark.triangle", style: .warning)
                                    }
                                }
                            }
                        }
                    }
                    safariRow(L10n.t("Сохранить оффлайн", "Save Offline"), "arrow.down.doc") {
                        dismiss()
                        store.saveOfflineArchiveCommand?()
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle(store.activeTab?.url?.host ?? L10n.t("Страница", "Page"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                }
            }
            .sheet(isPresented: $showShare) {
                if let url = store.activeTab?.url {
                    ShareSheet(items: [url])
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }

    private func safariQuickBtn(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.light()
            action()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                Text(title)
                    .font(ThemePalette.uiFont(11, weight: .medium))
                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(ThemePalette.surface(mode: settings.themeMode)))
        }
        .buttonStyle(LiquidPressStyle())
    }

    private func safariRow(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.light()
            action()
        } label: {
            HStack(spacing: 12) {
                Text(title)
                    .font(ThemePalette.uiFont(15.5, weight: .regular))
                    .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                Spacer()
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(ThemePalette.primaryText(highContrast: true).opacity(0.85))
            }
            .padding(.vertical, 2)
        }
        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
    }
}

// MARK: - Bookmarks, History, Downloads, Reader, Security, Share, Toast

struct BookmarksManagerView: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let primary = ThemePalette.primaryText(highContrast: true)
        let rowBg = ThemePalette.surface(mode: settings.themeMode)
        NavigationStack {
            List {
                if !store.readingList.isEmpty {
                    Section(L10n.t("Дочитать позже", "Read Later")) {
                        ForEach(store.readingList) { item in
                            Button {
                                store.openReadingItem(item)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(ThemePalette.online.opacity(0.16))
                                            .frame(width: 32, height: 32)
                                        Image(systemName: "bookmark.fill")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(ThemePalette.online)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .foregroundStyle(primary)
                                            .font(.system(size: 14.5, weight: .semibold))
                                            .lineLimit(1)
                                        let pct = Int((item.scrollProgress * 100).rounded())
                                        Text(pct > 2 ? "\(item.hostDisplay) • \(pct)%" : item.hostDisplay)
                                            .foregroundStyle(.secondary)
                                            .font(.system(size: 11.5))
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .listRowBackground(rowBg)
                            .swipeActions {
                                Button(L10n.t("Удалить", "Delete"), role: .destructive) {
                                    store.removeReadingItem(item)
                                }
                            }
                        }
                    }
                }
                Section(L10n.t("Избранное", "Favorites")) {
                    ForEach(store.favorites) { fav in
                        Button {
                            store.openInput(fav.urlString)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                FavoriteBrandIcon(item: fav, size: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(fav.title).foregroundStyle(primary).font(.system(size: 15, weight: .semibold))
                                    Text(fav.urlString).foregroundStyle(.secondary).font(.system(size: 11.5)).lineLimit(1)
                                }
                            }
                        }
                        .listRowBackground(rowBg)
                        .swipeActions {
                            Button(L10n.t("Удалить", "Delete"), role: .destructive) { store.deleteFavorite(fav) }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle(L10n.t("Избранное", "Favorites"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        store.editingFavorite = nil
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { store.showAddFavoriteSheet = true }
                    } label: { Image(systemName: "plus").foregroundStyle(primary) }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }.foregroundStyle(primary)
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }
}

struct HistoryView: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let primary = ThemePalette.primaryText(highContrast: true)
        let rowBg = ThemePalette.surface(mode: settings.themeMode)
        NavigationStack {
            List {
                if store.history.isEmpty {
                    Text(L10n.t("История пуста", "History is empty")).foregroundStyle(.secondary)
                        .listRowBackground(rowBg)
                } else {
                    ForEach(store.history) { entry in
                        Button {
                            store.openInput(entry.urlString)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title).foregroundStyle(primary).font(.system(size: 14.5, weight: .medium)).lineLimit(1)
                                Text(entry.urlString).foregroundStyle(.secondary).font(.system(size: 11.5)).lineLimit(1)
                            }
                        }
                        .listRowBackground(rowBg)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle(L10n.t("История", "History"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.t("Очистить", "Clear")) { store.clearHistory() }.foregroundStyle(ThemePalette.danger)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }.foregroundStyle(primary)
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }
}

struct DownloadsView: View {
    @ObservedObject var manager = DownloadsManager.shared
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var previewURL: URL?

    private func isVideoFile(_ name: String) -> Bool {
        let lower = name.lowercased()
        return [".mp4", ".mov", ".m4v", ".webm", ".ts"].contains { lower.hasSuffix($0) }
    }

    var body: some View {
        NavigationStack {
            List {
                if manager.items.isEmpty {
                    Text(L10n.t("Загрузок пока нет. Видео и файлы также доступны в приложении «Файлы» → DarkOnion.", "No downloads yet. Videos and files are also available in Files → DarkOnion."))
                        .font(ThemePalette.uiFont(13.5))
                        .foregroundStyle(.secondary)
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                } else {
                    ForEach(manager.items) { item in
                        let isVid = isVideoFile(item.filename)
                        VStack(alignment: .leading, spacing: 6) {
                            Button {
                                if item.isCompleted {
                                    previewURL = manager.fileURL(for: item)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    TelegramSquircleIcon(
                                        symbol: isVid ? "film.fill" : "doc.fill",
                                        colors: isVid
                                            ? [Color(hex: "0A84FF")]
                                            : [Color(hex: "5E5CE6")],
                                        size: 30
                                    )
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.filename)
                                            .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                                            .font(ThemePalette.uiFont(14.5, weight: .medium))
                                            .lineLimit(1)
                                        Text(item.errorMessage ?? (item.isCompleted ? item.formattedSize : "\(L10n.t("Загрузка", "Downloading")) \(Int(item.progress * 100))%…"))
                                            .font(.system(size: 12))
                                            .foregroundStyle(item.errorMessage != nil ? ThemePalette.danger : .secondary)
                                    }
                                    Spacer()
                                }
                            }
                            if !item.isCompleted && item.errorMessage == nil {
                                ProgressView(value: min(1.0, max(0.02, item.progress)))
                                    .tint(ThemePalette.online)
                            }
                        }
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                        .swipeActions(edge: .leading) {
                            if item.isCompleted && isVid {
                                Button(L10n.t("В Фото", "Photos")) {
                                    VideoDownloadService.shared.saveToPhotos(fileURL: manager.fileURL(for: item)) { ok, msg in
                                        BrowserStore.shared.showToast(msg, symbol: ok ? "photo.fill" : "exclamationmark.triangle", style: ok ? .success : .warning)
                                    }
                                }
                                .tint(ThemePalette.online)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(L10n.t("Удалить", "Delete"), role: .destructive) { manager.delete(item) }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle(L10n.t("Загрузки", "Downloads"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }.foregroundStyle(ThemePalette.primaryText(highContrast: true))
                }
            }
            .sheet(item: Binding(
                get: { previewURL.map { URLWrapper(url: $0) } },
                set: { previewURL = $0?.url }
            )) { wrapper in
                QuickLookPreview(url: wrapper.url)
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }
}

private struct URLWrapper: Identifiable {
    let id = UUID()
    let url: URL
}

struct QuickLookPreview: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> QLPreviewController {
        let vc = QLPreviewController()
        vc.dataSource = context.coordinator
        return vc
    }
    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }
    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
}

struct ReaderModeView: View {
    let title: String
    let blocks: [String]
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var fontSize: CGFloat = 17

    var body: some View {
        let primary = ThemePalette.primaryText(highContrast: true)
        let bodyText = ThemePalette.primaryText(highContrast: false)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(title)
                        .font(.system(size: fontSize + 8, weight: .bold, design: .serif))
                        .foregroundStyle(primary)
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, raw in
                        let parts = raw.split(separator: "::", maxSplits: 1).map(String.init)
                        let tag = parts.first ?? "p"
                        let text = parts.count > 1 ? parts[1] : raw
                        Text(text)
                            .font(.system(size: tag.hasPrefix("h") ? fontSize + 3 : fontSize, weight: tag.hasPrefix("h") ? .semibold : .regular, design: .serif))
                            .foregroundStyle(bodyText)
                            .lineSpacing(5)
                    }
                }
                .padding(20)
            }
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle(settings.themeMode == .oled ? L10n.t("Чтение OLED", "OLED Reader") : L10n.t("Чтение", "Reader"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack {
                        Button("A-") { fontSize = max(13, fontSize - 2) }.foregroundStyle(primary)
                        Button("A+") { fontSize = min(26, fontSize + 2) }.foregroundStyle(primary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Закрыть", "Close")) { dismiss() }.foregroundStyle(primary)
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }
}

struct SiteSecuritySheet: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let url = store.activeTab?.url
        let isOnion = url?.host?.hasSuffix(".onion") == true
        let isHTTPS = url?.scheme?.lowercased() == "https"
        let primary = ThemePalette.primaryText(highContrast: true)
        NavigationStack {
            List {
                Section(L10n.t("Соединение", "Connection")) {
                    row(L10n.t("Адрес", "Host"), url?.host ?? "—")
                    row(L10n.t("Протокол", "Protocol"), isOnion ? "Tor v3 Onion (E2EE)" : (isHTTPS ? "HTTPS TLS" : "HTTP"))
                    row(L10n.t("Маршрут", "Route"), tor.phase.isConnected ? tor.activeTransportLabel : L10n.t("Без Tor", "Direct"))
                    row(L10n.t("Пинг", "Ping"), tor.currentLatencyMs > 0 ? "\(tor.currentLatencyMs) \(L10n.t("мс", "ms"))" : "—")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle(L10n.t("Безопасность", "Security"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }.foregroundStyle(primary)
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(ThemePalette.primaryText(highContrast: true))
            Spacer()
            Text(v).foregroundStyle(.secondary).lineLimit(1)
        }
        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ToastBanner: View {
    let message: ToastMessage

    private var tint: Color {
        switch message.style {
        case .success: return ThemePalette.online
        case .warning: return ThemePalette.warning
        case .error: return ThemePalette.danger
        case .info: return .white
        }
    }

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: message.systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
            Text(message.text)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background {
            LiquidGlassBackground(shape: Capsule(), tintOpacity: 0.78, interactive: false)
        }
    }
}

struct SelectableAddressTextField: UIViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let textColor: UIColor
    let placeholderColor: UIColor
    let font: UIFont
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let tf = UITextField()
        tf.delegate = context.coordinator
        tf.keyboardType = .webSearch
        tf.returnKeyType = .go
        tf.autocorrectionType = .no
        tf.autocapitalizationType = .none
        tf.spellCheckingType = .no
        tf.font = font
        tf.textColor = textColor
        tf.tintColor = textColor
        tf.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: placeholderColor]
        )
        tf.text = text
        tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tf.addTarget(context.coordinator, action: #selector(Coordinator.textChanged(_:)), for: .editingChanged)
        return tf
    }

    func updateUIView(_ tf: UITextField, context: Context) {
        context.coordinator.parent = self
        if tf.text != text {
            tf.text = text
        }
        tf.textColor = textColor
        tf.font = font
        tf.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: placeholderColor]
        )
        if !context.coordinator.didAutoFocus {
            context.coordinator.didAutoFocus = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak tf] in
                guard let tf else { return }
                tf.becomeFirstResponder()
                if let t = tf.text, !t.isEmpty {
                    tf.selectAll(nil)
                }
            }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: SelectableAddressTextField
        var didAutoFocus = false

        init(_ parent: SelectableAddressTextField) { self.parent = parent }

        @objc func textChanged(_ sender: UITextField) {
            parent.text = sender.text ?? ""
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            if let t = textField.text, !t.isEmpty {
                DispatchQueue.main.async {
                    textField.selectedTextRange = textField.textRange(from: textField.beginningOfDocument, to: textField.endOfDocument)
                }
            }
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            textField.resignFirstResponder()
            parent.onSubmit()
            return true
        }
    }
}
