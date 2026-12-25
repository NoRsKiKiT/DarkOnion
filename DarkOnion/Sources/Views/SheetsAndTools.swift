import SwiftUI
import UIKit
import QuickLook

// MARK: - Address Editor Overlay (Instant Suggestions, Search Engines, Paste & Go, QR, Voice)

struct AddressEditorOverlay: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    let onVoiceTap: () -> Void
    @FocusState private var fieldFocused: Bool

    private var clipboardURLHint: String? {
        guard let str = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !str.isEmpty,
              str.count < 260,
              str.contains(".") || str.lowercased().hasPrefix("http") else { return nil }
        return str
    }

    private var matchedHistory: [HistoryEntry] {
        let q = store.addressInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return Array(store.history.prefix(4)) }
        return Array(store.history.filter {
            $0.title.lowercased().contains(q) || $0.urlString.lowercased().contains(q)
        }.prefix(5))
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.84)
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
                        .foregroundStyle(.white.opacity(0.55))
                    TextField("Поиск или .onion", text: $store.addressInput)
                        .foregroundStyle(.white)
                        .font(.system(size: 16))
                        .keyboardType(.webSearch)
                        .submitLabel(.go)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($fieldFocused)
                        .onSubmit {
                            store.openInput(store.addressInput)
                        }
                    if !store.addressInput.isEmpty {
                        Button { store.addressInput = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }
                    Button {
                        store.isEditingAddress = false
                        store.showQRScanner = true
                    } label: {
                        Image(systemName: "qrcode.viewfinder")
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    Button {
                        store.isEditingAddress = false
                        onVoiceTap()
                    } label: {
                        Image(systemName: "mic")
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background {
                    LiquidGlassBackground(shape: RoundedRectangle(cornerRadius: 18, style: .continuous), tintOpacity: 0.80, interactive: false)
                }

                // Quick Tor Search Engine Chips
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
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(ThemePalette.surfaceElevated(pureOLED: settings.pureOLEDBlack)))
                            }
                            .buttonStyle(LiquidPressStyle())
                        }
                    }
                }

                // Paste & Go suggestion
                if let clip = clipboardURLHint {
                    Button {
                        store.openInput(clip)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "doc.on.clipboard.fill")
                                .foregroundStyle(ThemePalette.online)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Перейти к скопированному")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text(clip)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(ThemePalette.secondaryText(highContrast: true))
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(ThemePalette.surface(pureOLED: settings.pureOLEDBlack)))
                    }
                    .buttonStyle(.plain)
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
                                        .foregroundStyle(.white.opacity(0.45))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(entry.title).font(.system(size: 14, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                                        Text(entry.urlString).font(.system(size: 11.5)).foregroundStyle(ThemePalette.secondaryText(highContrast: true)).lineLimit(1)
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
                    .background(RoundedRectangle(cornerRadius: 14).fill(ThemePalette.surface(pureOLED: settings.pureOLEDBlack)))
                }

                Button("Отмена") {
                    withAnimation(Motion.snappy()) { store.isEditingAddress = false }
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.72))
                .padding(.top, 4)

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                fieldFocused = true
            }
        }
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
                Section("Сайт") {
                    TextField("Название", text: $title)
                    TextField("https:// или .onion", text: $urlText)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Section("Иконка") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                        ForEach(symbols, id: \.self) { sym in
                            Button {
                                selectedSymbol = sym
                                Haptics.selection()
                            } label: {
                                TelegramSquircleIcon(symbol: sym, colors: [Color(hex: selectedHex), Color(hex: selectedHex).opacity(0.55)], size: 42)
                                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(selectedSymbol == sym ? Color.white : .clear, lineWidth: 2))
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
                                    .overlay(Circle().strokeBorder(selectedHex == hex ? Color.white : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
            .navigationTitle(store.editingFavorite == nil ? "Добавить сайт" : "Изменить")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { dismiss() }.foregroundStyle(.white.opacity(0.8))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Сохранить") {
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
                    .foregroundStyle(.white)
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
        .preferredColorScheme(.dark)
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
                if let url = store.activeTab?.url {
                    Section {
                        Button {
                            dismiss()
                            store.showSiteSecurity = true
                        } label: {
                            HStack(spacing: 12) {
                                OnionShieldGlyph(statusColor: url.host?.hasSuffix(".onion") == true ? ThemePalette.online : .white.opacity(0.7), size: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(store.activeTab?.title ?? "Страница").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                    Text(url.host ?? url.absoluteString).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                        .listRowBackground(ThemePalette.surface(pureOLED: settings.pureOLEDBlack))
                    }
                }

                Section("Действия") {
                    row("Настройки этого сайта", "slider.horizontal.3", ["3B82F6", "1D4ED8"]) {
                        dismiss(); store.showPerSiteSheet = true
                    }
                    row("Видео плеер HUD (±10с / скорость)", "play.rectangle.fill", ["EF4444", "991B1B"]) {
                        dismiss(); withAnimation(Motion.snappy()) { store.showVideoHUD = true }
                    }
                    row("Сохранить страницу оффлайн", "arrow.down.doc.fill", ["0EA5E9", "0369A1"]) {
                        dismiss(); store.saveOfflineArchiveCommand?()
                    }
                    row("Перевести текст на фото (OCR)", "text.viewfinder", ["10B981", "047857"]) {
                        dismiss()
                        store.extractImagesForOCRCommand? { urls in
                            guard let first = urls.first else {
                                store.ocrExtractedText = "Фото на странице не найдены."
                                store.showOCRTranslator = true
                                return
                            }
                            Task {
                                if let data = await ImageOCRService.downloadImageData(from: first, usingTor: tor.phase.isConnected),
                                   let img = UIImage(data: data) {
                                    let txt = await ImageOCRService.recognizeText(from: img)
                                    await MainActor.run {
                                        store.ocrExtractedText = txt.isEmpty ? "Текст на изображении не найден." : txt
                                        store.showOCRTranslator = true
                                    }
                                } else {
                                    await MainActor.run {
                                        store.showToast("Не удалось загрузить фото", symbol: "exclamationmark.triangle", style: .warning)
                                    }
                                }
                            }
                        }
                    }
                    row("Оффлайн-архив", "tray.full.fill", ["6366F1", "4338CA"]) {
                        dismiss(); store.showOfflineArchive = true
                    }
                    row("Обновить страницу", "arrow.clockwise", ["3B82F6", "1D4ED8"]) {
                        store.reloadCommand?(); dismiss()
                    }
                    row("Найти на странице", "text.magnifyingglass", ["6366F1", "4338CA"]) {
                        dismiss()
                        withAnimation(Motion.snappy()) { store.showFindInPage = true }
                    }
                    row("Режим чтения OLED", "doc.plaintext", ["14B8A6", "0F766E"]) {
                        dismiss()
                        store.extractReaderCommand? { title, blocks in
                            store.readerTitle = title
                            store.readerBlocks = blocks
                            store.showReaderMode = true
                        }
                    }
                    row(settings.forceDarkWebsites ? "Выключить тёмный CSS" : "Тёмный OLED CSS для сайта", "moon.fill", ["A855F7", "6B21A8"]) {
                        settings.forceDarkWebsites.toggle()
                        store.toggleDarkCSSCommand?(settings.forceDarkWebsites)
                        dismiss()
                    }
                    row((store.activeTab?.desktopMode ?? false) ? "Мобильная версия" : "Версия для ПК", "desktopcomputer", ["64748B", "334155"]) {
                        store.toggleDesktopModeForActiveTab()
                        dismiss()
                    }
                    row("Добавить в Избранное", "star.fill", ["F59E0B", "B45309"]) {
                        if let tab = store.activeTab, let url = tab.url {
                            store.addFavorite(title: tab.title, urlString: url.absoluteString)
                        }
                        dismiss()
                    }
                    row("Отправить в «\(settings.effectiveVaultName)»", "lock.fill", ["EF4444", "991B1B"]) {
                        store.sendActiveTabToVault()
                        dismiss()
                    }
                    row("Поделиться ссылкой", "square.and.arrow.up", ["10B981", "047857"]) {
                        showShare = true
                    }
                    row("Новая цепочка Tor", "arrow.triangle.2.circlepath", ["9333EA", "581C87"]) {
                        tor.requestNewCircuit()
                        dismiss()
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
            .navigationTitle("Страница")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }.foregroundStyle(.white)
                }
            }
            .sheet(isPresented: $showShare) {
                if let url = store.activeTab?.url {
                    ShareSheet(items: [url])
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func row(_ title: String, _ symbol: String, _ hexes: [String], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                TelegramSquircleIcon(symbol: symbol, colors: hexes.map(Color.init(hex:)), size: 28)
                Text(title).foregroundStyle(.white).font(.system(size: 15, weight: .medium))
                Spacer()
            }
        }
        .listRowBackground(ThemePalette.surface(pureOLED: settings.pureOLEDBlack))
    }
}

// MARK: - Bookmarks, History, Downloads, Reader, Security, Share, Toast

struct BookmarksManagerView: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.favorites) { fav in
                    Button {
                        store.openInput(fav.urlString)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            FavoriteBrandIcon(item: fav, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(fav.title).foregroundStyle(.white).font(.system(size: 15, weight: .semibold))
                                Text(fav.urlString).foregroundStyle(.secondary).font(.system(size: 11.5)).lineLimit(1)
                            }
                        }
                    }
                    .listRowBackground(ThemePalette.surface(pureOLED: settings.pureOLEDBlack))
                    .swipeActions {
                        Button("Удалить", role: .destructive) { store.deleteFavorite(fav) }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
            .navigationTitle("Избранное")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        store.editingFavorite = nil
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { store.showAddFavoriteSheet = true }
                    } label: { Image(systemName: "plus").foregroundStyle(.white) }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }.foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct HistoryView: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if store.history.isEmpty {
                    Text("История пуста").foregroundStyle(.secondary)
                        .listRowBackground(ThemePalette.surface(pureOLED: settings.pureOLEDBlack))
                } else {
                    ForEach(store.history) { entry in
                        Button {
                            store.openInput(entry.urlString)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title).foregroundStyle(.white).font(.system(size: 14.5, weight: .medium)).lineLimit(1)
                                Text(entry.urlString).foregroundStyle(.secondary).font(.system(size: 11.5)).lineLimit(1)
                            }
                        }
                        .listRowBackground(ThemePalette.surface(pureOLED: settings.pureOLEDBlack))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
            .navigationTitle("История")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Очистить") { store.clearHistory() }.foregroundStyle(ThemePalette.danger)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }.foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct DownloadsView: View {
    @ObservedObject var manager = DownloadsManager.shared
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var previewURL: URL?

    var body: some View {
        NavigationStack {
            List {
                if manager.items.isEmpty {
                    Text("Загрузок пока нет. Файлы также доступны в приложении «Файлы» → DarkOnion.")
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .listRowBackground(ThemePalette.surface(pureOLED: settings.pureOLEDBlack))
                } else {
                    ForEach(manager.items) { item in
                        Button {
                            if item.isCompleted {
                                previewURL = manager.fileURL(for: item)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                TelegramSquircleIcon(symbol: "doc.fill", colors: [Color(hex: "3B82F6"), Color(hex: "1E40AF")], size: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.filename).foregroundStyle(.white).font(.system(size: 14.5, weight: .medium)).lineLimit(1)
                                    Text(item.isCompleted ? item.formattedSize : "Загрузка \(Int(item.progress * 100))%…")
                                        .font(.system(size: 12)).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .listRowBackground(ThemePalette.surface(pureOLED: settings.pureOLEDBlack))
                        .swipeActions {
                            Button("Удалить", role: .destructive) { manager.delete(item) }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(pureOLED: settings.pureOLEDBlack).ignoresSafeArea())
            .navigationTitle("Загрузки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }.foregroundStyle(.white)
                }
            }
            .sheet(item: Binding(
                get: { previewURL.map { URLWrapper(url: $0) } },
                set: { previewURL = $0?.url }
            )) { wrapper in
                QuickLookPreview(url: wrapper.url)
            }
        }
        .preferredColorScheme(.dark)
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
    @Environment(\.dismiss) private var dismiss
    @State private var fontSize: CGFloat = 17

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(title)
                        .font(.system(size: fontSize + 8, weight: .bold, design: .serif))
                        .foregroundStyle(.white)
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, raw in
                        let parts = raw.split(separator: "::", maxSplits: 1).map(String.init)
                        let tag = parts.first ?? "p"
                        let text = parts.count > 1 ? parts[1] : raw
                        Text(text)
                            .font(.system(size: tag.hasPrefix("h") ? fontSize + 3 : fontSize, weight: tag.hasPrefix("h") ? .semibold : .regular, design: .serif))
                            .foregroundStyle(Color(hex: "E5E7EB"))
                            .lineSpacing(5)
                    }
                }
                .padding(20)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Чтение OLED")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack {
                        Button("A-") { fontSize = max(13, fontSize - 2) }.foregroundStyle(.white)
                        Button("A+") { fontSize = min(26, fontSize + 2) }.foregroundStyle(.white)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Закрыть") { dismiss() }.foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct SiteSecuritySheet: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let url = store.activeTab?.url
        let isOnion = url?.host?.hasSuffix(".onion") == true
        let isHTTPS = url?.scheme?.lowercased() == "https"
        NavigationStack {
            List {
                Section("Соединение") {
                    row("Адрес", url?.host ?? "—")
                    row("Протокол", isOnion ? "Tor v3 Onion (E2EE)" : (isHTTPS ? "HTTPS TLS" : "HTTP"))
                    row("Маршрут", tor.phase.isConnected ? tor.activeTransportLabel : "Без Tor")
                    row("Пинг", tor.currentLatencyMs > 0 ? "\(tor.currentLatencyMs) мс" : "—")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Безопасность")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }.foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(.white)
            Spacer()
            Text(v).foregroundStyle(.secondary).lineLimit(1)
        }
        .listRowBackground(ThemePalette.surface(pureOLED: true))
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
