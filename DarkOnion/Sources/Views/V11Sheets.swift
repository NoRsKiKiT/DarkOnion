import SwiftUI
import UIKit
import PhotosUI
import QuickLook
#if canImport(Translation)
import Translation
#endif

// MARK: - Swipe-Down Instant Tab & History Search (Safari-style)

struct TabSearchOverlay: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var vaultAuth: VaultAuthManager
    @State private var query = ""
    @FocusState private var focused: Bool

    private var matchedTabs: [TabItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let allowed = store.tabs.filter { $0.scope != .vault || vaultAuth.isUnlocked }
        if q.isEmpty { return Array(allowed.prefix(12)) }
        return allowed.filter {
            $0.title.lowercased().contains(q) || ($0.urlString?.lowercased().contains(q) ?? false)
        }
    }

    private var matchedHistory: [HistoryEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return Array(store.history.prefix(6)) }
        return Array(store.history.filter {
            $0.title.lowercased().contains(q) || $0.urlString.lowercased().contains(q)
        }.prefix(8))
    }

    var body: some View {
        NavigationStack {
            List {
                Section(L10n.t("Открытые вкладки (\(matchedTabs.count))", "Open Tabs (\(matchedTabs.count))")) {
                    ForEach(matchedTabs) { tab in
                        Button {
                            store.selectTab(tab)
                            store.showTabSearch = false
                        } label: {
                            HStack(spacing: 11) {
                                Image(systemName: tab.scope == .vault ? "lock.fill" : (tab.scope == .incognito ? "eyeglasses" : "safari"))
                                    .foregroundStyle(tab.scope == .vault ? Color(hex: "FBBF24") : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tab.title).foregroundStyle(ThemePalette.primaryText(highContrast: true)).lineLimit(1)
                                    Text(tab.hostDisplay).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                    }
                }
                if !matchedHistory.isEmpty {
                    Section(L10n.t("История", "History")) {
                        ForEach(matchedHistory) { h in
                            Button {
                                store.openInput(h.urlString, inNewTab: true)
                                store.showTabSearch = false
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(h.title).foregroundStyle(ThemePalette.primaryText(highContrast: true)).lineLimit(1)
                                    Text(h.urlString).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .searchable(text: $query, prompt: L10n.t("Поиск по вкладкам и истории", "Search tabs and history"))
            .navigationTitle(L10n.t("Поиск вкладок", "Tab Search"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Закрыть", "Close")) { store.showTabSearch = false }
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }
}

// MARK: - Per-Site Settings Sheet

struct PerSiteSettingsSheet: View {
    let host: String
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: BrowserStore
    @Environment(\.dismiss) private var dismiss

    @State private var pref = SitePreference(host: "")

    var body: some View {
        NavigationStack {
            Form {
                Section(host.isEmpty ? L10n.t("Текущий сайт", "Current Site") : host) {
                    Toggle(L10n.t("Разрешить JavaScript", "Allow JavaScript"), isOn: $pref.allowJavaScript)
                    Toggle(L10n.t("Анти-редирект и блок попапов", "Anti-Redirect & Popups"), isOn: $pref.antiRedirectEnabled)
                }
                Section(L10n.t("Блокировщик рекламы", "Ad Blocker")) {
                    Picker(L10n.t("Режим для сайта", "Mode for site"), selection: Binding(
                        get: { pref.adBlockOverride ?? settings.adBlockMode },
                        set: { pref.adBlockOverride = $0 }
                    )) {
                        ForEach(AdBlockMode.allCases) { m in Text(m.title).tag(m) }
                    }
                }
                Section(L10n.t("Cookie-баннеры и заглушки", "Cookie Banners")) {
                    Picker(L10n.t("Режим для сайта", "Mode for site"), selection: Binding(
                        get: { pref.cookieModeOverride ?? settings.cookieBannerMode },
                        set: { pref.cookieModeOverride = $0 }
                    )) {
                        ForEach(CookieBannerMode.allCases) { m in Text(m.title).tag(m) }
                    }
                }
                Section(L10n.t("Отображение", "Display")) {
                    Toggle(L10n.t("Тёмный OLED CSS", "Force Dark OLED CSS"), isOn: Binding(
                        get: { pref.forceDarkCSS ?? settings.forceDarkWebsites },
                        set: { pref.forceDarkCSS = $0 }
                    ))
                    Toggle(L10n.t("Версия для ПК", "Desktop Website"), isOn: Binding(
                        get: { pref.desktopMode ?? false },
                        set: { pref.desktopMode = $0 }
                    ))
                }
                Section {
                    Button(L10n.t("Сбросить настройки сайта", "Reset site overrides"), role: .destructive) {
                        settings.sitePreferences.removeValue(forKey: host.lowercased())
                        store.reloadCommand?()
                        dismiss()
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle(L10n.t("Настройки сайта", "Site Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.t("Отмена", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Сохранить", "Save")) {
                        pref.host = host
                        settings.setPreference(pref)
                        store.reloadCommand?()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                pref = settings.preference(for: host)
                pref.host = host
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }
}

// MARK: - Offline Archive View (Saved Comic Chapters & Images)

struct OfflineArchiveView: View {
    @ObservedObject var manager = OfflineArchiveManager.shared
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var previewURL: URL?

    var body: some View {
        NavigationStack {
            List {
                if manager.items.isEmpty {
                    Text(L10n.t("Архив пуст. В меню страницы нажмите «Сохранить оффлайн» или зажмите любое фото.", "Archive is empty. Use Save Offline in Page Menu or long-press any photo."))
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                } else {
                    ForEach(manager.items) { item in
                        Button {
                            let url = manager.fileURL(for: item)
                            if item.kind == .webArchive {
                                store.newTab(scope: store.activeScope, url: url, makeActive: true)
                                dismiss()
                            } else {
                                previewURL = url
                            }
                        } label: {
                            HStack(spacing: 12) {
                                TelegramSquircleIcon(
                                    symbol: item.kind == .image ? "photo.fill" : "doc.richtext.fill",
                                    colors: item.kind == .image
                                        ? [Color(hex: "0EA5A4")]
                                        : [Color(hex: "5E5CE6")],
                                    size: 32
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).foregroundStyle(ThemePalette.primaryText(highContrast: true)).font(.system(size: 14.5, weight: .semibold)).lineLimit(1)
                                    Text("\(item.kind == .image ? "Фото" : "Страница") • \(item.formattedSize)")
                                        .font(.system(size: 12)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                        .swipeActions {
                            Button(L10n.t("Удалить", "Delete"), role: .destructive) { manager.delete(item) }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle(L10n.t("Оффлайн-архив", "Offline Archive"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !manager.items.isEmpty {
                        Button(L10n.t("Очистить", "Clear"), role: .destructive) { manager.clearAll() }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }
                }
            }
            .sheet(item: Binding(
                get: { previewURL.map { URLItem(url: $0) } },
                set: { previewURL = $0?.url }
            )) { w in
                QuickLookPreview(url: w.url)
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }
}

private struct URLItem: Identifiable { let id = UUID(); let url: URL }

// MARK: - OCR & Photo Text Translator Sheet (Apple Vision + Native Translation)

struct OCRTranslatorSheet: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var showTranslationUI = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(L10n.t("Распознанный текст с изображения (Apple Vision):", "Recognized text from image (Apple Vision):"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)

                TextEditor(text: $store.ocrExtractedText)
                    .font(.system(size: 15))
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(ThemePalette.surface(mode: settings.themeMode)))
                    .foregroundStyle(ThemePalette.primaryText(highContrast: true))

                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = store.ocrExtractedText
                        store.showToast(L10n.t("Текст скопирован", "Copied"), symbol: "doc.on.doc", style: .success)
                    } label: {
                        Label(L10n.t("Копировать", "Copy"), systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(ThemePalette.surface(mode: settings.themeMode)))
                    }
                    .foregroundStyle(ThemePalette.primaryText(highContrast: true))

                    if #available(iOS 17.4, *) {
                        Button {
                            showTranslationUI = true
                        } label: {
                            Label(L10n.t("Перевести", "Translate"), systemImage: "translate")
                                .fontWeight(.semibold)
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(ThemePalette.online))
                        }
                    }
                }
                Spacer()
            }
            .padding(16)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle(L10n.t("Перевод текста с фото", "Photo Text Translator"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }
                }
            }
            .modifier(TranslationPresentationModifier(isPresented: $showTranslationUI, text: store.ocrExtractedText))
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }
}

private struct TranslationPresentationModifier: ViewModifier {
    @Binding var isPresented: Bool
    let text: String

    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(iOS 17.4, *) {
            content.translationPresentation(isPresented: $isPresented, text: text)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

// MARK: - Floating Advanced Video HUD (±10s, 0.5x-3x Speed, PiP, Max Brightness, Screen Lock)

struct VideoHUDOverlay: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var settings: AppSettings
    @State private var originalBrightness: CGFloat = UIScreen.main.brightness
    private let speeds: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0]

    private var isLight: Bool { settings.themeMode == .light }
    private var iconTint: Color { isLight ? Color(hex: "1C1C1E") : .white }

    var body: some View {
        HStack(spacing: 12) {
            if store.videoLocked {
                Button {
                    store.videoLocked = false
                    store.bumpVideoHUDTimer()
                    Haptics.medium()
                } label: {
                    Label(L10n.t("Разблокировать экран", "Unlock Screen"), systemImage: "lock.open.fill")
                        .font(ThemePalette.uiFont(13, weight: .semibold))
                        .foregroundStyle(iconTint)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
            } else {
                Button { store.videoSeekCommand?(-10); store.bumpVideoHUDTimer(); Haptics.light() } label: {
                    Image(systemName: "gobackward.10").font(.system(size: 18)).foregroundStyle(iconTint)
                }
                Menu {
                    ForEach(speeds, id: \.self) { sp in
                        Button("\(String(format: "%g", sp))×") {
                            store.videoSpeed = sp
                            store.videoSpeedCommand?(sp)
                            store.bumpVideoHUDTimer()
                            Haptics.selection()
                        }
                    }
                } label: {
                    Text("\(String(format: "%g", store.videoSpeed))×")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(iconTint)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(iconTint.opacity(0.16)))
                }
                Button { store.videoSeekCommand?(10); store.bumpVideoHUDTimer(); Haptics.light() } label: {
                    Image(systemName: "goforward.10").font(.system(size: 18)).foregroundStyle(iconTint)
                }
                Button { store.videoPiPCommand?(); store.bumpVideoHUDTimer(); Haptics.light() } label: {
                    Image(systemName: "pip.enter").font(.system(size: 16)).foregroundStyle(iconTint)
                }
                Button {
                    store.cancelVideoHUDAutoHide()
                    store.rescanVideosCommand?()
                    store.showVideoDownloader = true
                    Haptics.medium()
                } label: {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(store.detectedVideos.isEmpty ? iconTint.opacity(0.75) : Color(hex: "0A84FF"))
                }
                Button {
                    if store.videoBrightnessBoost {
                        UIScreen.main.brightness = originalBrightness
                    } else {
                        originalBrightness = UIScreen.main.brightness
                        UIScreen.main.brightness = 1.0
                    }
                    store.videoBrightnessBoost.toggle()
                    store.bumpVideoHUDTimer()
                    Haptics.selection()
                } label: {
                    Image(systemName: store.videoBrightnessBoost ? "sun.max.fill" : "sun.max")
                        .font(.system(size: 16))
                        .foregroundStyle(store.videoBrightnessBoost ? Color(hex: "FBBF24") : iconTint)
                }
                Button { store.videoLocked = true; store.cancelVideoHUDAutoHide(); Haptics.medium() } label: {
                    Image(systemName: "lock.fill").font(.system(size: 15)).foregroundStyle(iconTint)
                }
                Button {
                    if store.videoBrightnessBoost {
                        UIScreen.main.brightness = originalBrightness
                        store.videoBrightnessBoost = false
                    }
                    store.cancelVideoHUDAutoHide()
                    store.showVideoHUD = false
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(iconTint.opacity(0.60))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background {
            LiquidGlassBackground(shape: Capsule(), tintOpacity: settings.glassOpacity, interactive: true)
        }
        .onAppear {
            if !store.videoLocked { store.bumpVideoHUDTimer() }
        }
        .onDisappear {
            store.cancelVideoHUDAutoHide()
            if store.videoBrightnessBoost {
                UIScreen.main.brightness = originalBrightness
                store.videoBrightnessBoost = false
            }
        }
    }
}

// MARK: - Video Quality & Destination Picker Sheet (In-Player Download Button)

struct VideoDownloaderSheet: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var downloader = VideoDownloadService.shared
    @Environment(\.dismiss) private var dismiss

    @State private var destination: VideoSaveDestination = .photos
    @State private var manualURL = ""
    @State private var hlsVariantsByID: [String: [HLSQualityVariant]] = [:]
    @State private var drmVideoIDs: Set<String> = []
    @State private var loadingVariantIDs: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                Section(L10n.t("КУДА СОХРАНИТЬ", "SAVE TO")) {
                    Picker(L10n.t("Куда сохранить", "Destination"), selection: $destination) {
                        ForEach(VideoSaveDestination.allCases) { d in
                            Label(d.title, systemImage: d.systemImage).tag(d)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                }

                if store.detectedVideos.isEmpty {
                    Section {
                        VStack(spacing: 8) {
                            Image(systemName: "film.stack")
                                .font(.system(size: 32, weight: .light))
                                .foregroundStyle(.secondary)
                            Text(L10n.t("Запустите видео на странице — здесь появится меню качества", "Play a video on the page to pick quality here"))
                                .font(ThemePalette.uiFont(13))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                    }
                } else {
                    Section(L10n.t("КАЧЕСТВО И ПОТОКИ (\(store.detectedVideos.count))", "QUALITY & STREAMS (\(store.detectedVideos.count))")) {
                        ForEach(store.detectedVideos) { item in
                            videoRow(item)
                                .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                        }
                    }
                }

                Section(L10n.t("ПО ПРЯМОЙ ССЫЛКЕ", "DIRECT LINK")) {
                    HStack(spacing: 8) {
                        TextField("https://.../video.mp4 / .m3u8", text: $manualURL)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        Button(L10n.t("Скачать", "Save")) {
                            let trimmed = manualURL.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard let url = URL(string: trimmed) else { return }
                            let fmt: VideoStreamFormat = trimmed.lowercased().contains(".m3u8") ? .hls : (trimmed.lowercased().contains(".webm") ? .webm : .mp4)
                            let item = DetectedVideoItem(id: trimmed, urlString: trimmed, title: store.activeTab?.title ?? "video", format: fmt, qualityHint: "Оригинал", pageHost: url.host ?? "")
                            startDownload(item, variantURL: nil)
                            manualURL = ""
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(Color(hex: "0A84FF"))
                        .disabled(manualURL.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle(L10n.t("Скачать видео", "Download Video"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
        .onAppear {
            store.rescanVideosCommand?()
            for item in store.detectedVideos where item.format == .hls {
                loadHLSQualities(for: item)
            }
        }
    }

    private func videoRow(_ item: DetectedVideoItem) -> some View {
        let isActive = downloader.activeVideoIDs.contains(item.id)
        let pct = downloader.progressByID[item.id] ?? 0
        let status = downloader.statusByID[item.id]
        let isDRM = drmVideoIDs.contains(item.id)
        let variants = hlsVariantsByID[item.id] ?? []
        let loadingVar = loadingVariantIDs.contains(item.id)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                TelegramSquircleIcon(
                    symbol: item.format == .hls ? "antenna.radiowaves.left.and.right" : "film.fill",
                    colors: item.format == .hls ? [Color(hex: "7C5CBF")] : [Color(hex: "0A84FF")],
                    size: 30
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(ThemePalette.uiFont(14, weight: .semibold))
                        .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Text(item.format.rawValue)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6).padding(.vertical, 1.5)
                            .background(Capsule().fill(Color(hex: "0A84FF").opacity(0.16)))
                            .foregroundStyle(Color(hex: "0A84FF"))
                        Text(item.qualityHint.isEmpty ? L10n.t("Оригинал", "Original") : item.qualityHint)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if isActive {
                    Button { downloader.cancel(videoID: item.id) } label: {
                        Image(systemName: "stop.circle.fill").font(.system(size: 26)).foregroundStyle(ThemePalette.danger)
                    }
                    .buttonStyle(.plain)
                } else if isDRM {
                    Text("DRM")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(ThemePalette.danger)
                } else if item.format == .hls && loadingVar {
                    ProgressView()
                } else if !variants.isEmpty {
                    Menu {
                        ForEach(variants) { v in
                            Button {
                                startDownload(item, variantURL: v.url)
                            } label: {
                                Label(
                                    v.bitrateText.isEmpty ? v.label : "\(v.label) (\(v.bitrateText))",
                                    systemImage: "arrow.down.circle"
                                )
                            }
                        }
                    } label: {
                        Text(L10n.t("Качество", "Quality"))
                            .font(ThemePalette.uiFont(12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color(hex: "0A84FF")))
                    }
                } else {
                    Button { startDownload(item, variantURL: nil) } label: {
                        Text(L10n.t("Оригинал", "Original"))
                            .font(ThemePalette.uiFont(12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color(hex: "0A84FF")))
                    }
                    .buttonStyle(.plain)
                }
            }
            if isDRM {
                Text(L10n.t("Поток защищён DRM / шифрованием — скачать без ключа нельзя.", "Stream is DRM/key protected and cannot be downloaded."))
                    .font(ThemePalette.uiFont(11.5))
                    .foregroundStyle(ThemePalette.danger)
            }
            if isActive || (status != nil && pct > 0) {
                VStack(alignment: .leading, spacing: 3) {
                    ProgressView(value: min(1.0, max(0.02, pct))).tint(Color(hex: "0A84FF"))
                    if let status {
                        Text(status).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func loadHLSQualities(for item: DetectedVideoItem) {
        guard let url = item.url, hlsVariantsByID[item.id] == nil, !loadingVariantIDs.contains(item.id) else { return }
        loadingVariantIDs.insert(item.id)
        let fetchBlock: (@escaping (String?, String?, String?) -> Void) -> Void = { cb in
            if let hook = store.fetchCookiesForURLCommand {
                hook(url) { c, r, ua in cb(c, r, ua) }
            } else {
                cb(nil, store.activeTab?.urlString, nil)
            }
        }
        fetchBlock { cookie, referer, ua in
            Task {
                let res = await downloader.fetchHLSVariants(
                    from: url,
                    referer: referer ?? store.activeTab?.urlString,
                    cookieHeader: cookie,
                    userAgent: ua,
                    useTorProxy: tor.phase.isConnected
                )
                await MainActor.run {
                    loadingVariantIDs.remove(item.id)
                    if res.isDRM { drmVideoIDs.insert(item.id) }
                    else if !res.variants.isEmpty { hlsVariantsByID[item.id] = res.variants }
                }
            }
        }
    }

    private func startDownload(_ item: DetectedVideoItem, variantURL: URL?) {
        guard let url = variantURL ?? item.url else { return }
        let dest = destination
        if let hook = store.fetchCookiesForURLCommand {
            hook(url) { cookieHeader, referer, ua in
                downloader.download(
                    video: item,
                    overrideVariantURL: variantURL,
                    destination: dest,
                    referer: referer ?? store.activeTab?.urlString,
                    cookieHeader: cookieHeader,
                    userAgent: ua,
                    useTorProxy: tor.phase.isConnected
                )
            }
        } else {
            downloader.download(
                video: item,
                overrideVariantURL: variantURL,
                destination: dest,
                referer: store.activeTab?.urlString,
                cookieHeader: nil,
                userAgent: nil,
                useTorProxy: tor.phase.isConnected
            )
        }
    }
}
