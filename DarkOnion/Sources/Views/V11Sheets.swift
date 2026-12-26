import SwiftUI
import UIKit
import PhotosUI
import QuickLook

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

    private var rowBg: Color { ThemePalette.surface(mode: settings.themeMode) }

    var body: some View {
        NavigationStack {
            Form {
                Section(host.isEmpty ? L10n.t("Текущий сайт", "Current Site") : host) {
                    Toggle(L10n.t("Запросить настольную версию", "Request Desktop Website"), isOn: Binding(
                        get: { pref.desktopMode ?? settings.defaultDesktopMode },
                        set: { pref.desktopMode = $0 }
                    )).listRowBackground(rowBg)
                    Toggle(L10n.t("Автоматический режим чтения", "Use Reader Automatically"), isOn: $pref.autoReaderMode)
                        .listRowBackground(rowBg)
                    Toggle(L10n.t("Авто-перевод сайта и фото", "Auto-translate Site & Photos"), isOn: $pref.autoTranslateRU)
                        .listRowBackground(rowBg)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(L10n.t("Масштаб страницы", "Page Zoom"))
                            Spacer()
                            let z = pref.pageZoom ?? settings.defaultPageZoom
                            Text("\(Int((z * 100).rounded()))%")
                                .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(settings.accentPalette.color)
                        }
                        Slider(
                            value: Binding(
                                get: { pref.pageZoom ?? settings.defaultPageZoom },
                                set: { pref.pageZoom = $0; store.applyPageZoomCommand?($0) }
                            ),
                            in: 0.85...1.50,
                            step: 0.05
                        )
                        .tint(settings.accentPalette.color)
                    }.listRowBackground(rowBg)
                }

                Section(L10n.t("Отображение", "Display")) {
                    Toggle(L10n.t("Тёмный OLED CSS", "Force Dark OLED CSS"), isOn: Binding(
                        get: { pref.forceDarkCSS ?? settings.forceDarkWebsites },
                        set: { pref.forceDarkCSS = $0 }
                    )).listRowBackground(rowBg)
                    Toggle(L10n.t("Блокировать автовоспроизведение видео", "Block Video Autoplay"), isOn: Binding(
                        get: { pref.blockAutoplay ?? settings.blockAutoplay },
                        set: { pref.blockAutoplay = $0 }
                    )).listRowBackground(rowBg)
                }

                Section(L10n.t("Блокировщики и приватность", "Blockers & Privacy")) {
                    Picker(L10n.t("Блокировщик контента", "Content Blocker"), selection: Binding(
                        get: { pref.adBlockOverride ?? settings.adBlockMode },
                        set: { pref.adBlockOverride = $0 }
                    )) {
                        ForEach(AdBlockMode.allCases) { m in Text(m.title).tag(m) }
                    }.listRowBackground(rowBg)
                    Picker(L10n.t("Cookie-баннеры", "Cookie Banners"), selection: Binding(
                        get: { pref.cookieModeOverride ?? settings.cookieBannerMode },
                        set: { pref.cookieModeOverride = $0 }
                    )) {
                        ForEach(CookieBannerMode.allCases) { m in Text(m.title).tag(m) }
                    }.listRowBackground(rowBg)
                    Toggle(L10n.t("Разрешить JavaScript", "Allow JavaScript"), isOn: $pref.allowJavaScript)
                        .listRowBackground(rowBg)
                    Toggle(L10n.t("Анти-редирект и попапы", "Anti-Redirect & Popups"), isOn: $pref.antiRedirectEnabled)
                        .listRowBackground(rowBg)
                }

                Section(L10n.t("Разрешения (как в Safari)", "Permissions (Safari-style)")) {
                    Picker(L10n.t("Камера", "Camera"), selection: $pref.cameraPermission) {
                        ForEach(SitePermissionPolicy.allCases) { p in Text(p.title).tag(p) }
                    }.listRowBackground(rowBg)
                    Picker(L10n.t("Микрофон", "Microphone"), selection: $pref.microphonePermission) {
                        ForEach(SitePermissionPolicy.allCases) { p in Text(p.title).tag(p) }
                    }.listRowBackground(rowBg)
                    Picker(L10n.t("Геолокация", "Location"), selection: $pref.geolocationPermission) {
                        ForEach(SitePermissionPolicy.allCases) { p in Text(p.title).tag(p) }
                    }.listRowBackground(rowBg)
                    Picker(L10n.t("Внешние приложения", "External Apps"), selection: $pref.externalAppsPolicy) {
                        ForEach(SitePermissionPolicy.allCases) { p in Text(p.title).tag(p) }
                    }.listRowBackground(rowBg)
                    Picker(L10n.t("Загрузки", "Downloads"), selection: $pref.downloadsPolicy) {
                        ForEach(SitePermissionPolicy.allCases) { p in Text(p.title).tag(p) }
                    }.listRowBackground(rowBg)
                }

                Section(L10n.t("Данные сайта", "Website Data")) {
                    Button {
                        Haptics.light()
                        store.clearSiteDataCommand?(host)
                        store.showToast(L10n.t("Данные сайта очищены", "Site data cleared"), symbol: "sparkles", style: .success)
                    } label: {
                        Text(L10n.t("Очистить кэш и cookies этого сайта", "Clear cache & cookies for this site"))
                            .foregroundStyle(settings.accentPalette.color)
                    }.listRowBackground(rowBg)

                    Button(L10n.t("Сбросить настройки сайта", "Reset site overrides"), role: .destructive) {
                        let clean = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            .replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
                        settings.sitePreferences.removeValue(forKey: clean)
                        settings.sitePreferences.removeValue(forKey: host.lowercased())
                        store.reloadCommand?()
                        dismiss()
                    }.listRowBackground(rowBg)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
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
                        store.applyPageZoomCommand?(pref.pageZoom ?? settings.defaultPageZoom)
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

// MARK: - Single Selected Video Quality & Destination Picker Sheet

struct VideoDownloaderSheet: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var downloader = VideoDownloadService.shared
    @Environment(\.dismiss) private var dismiss

    @State private var destination: VideoSaveDestination = .photos
    @State private var manualURL = ""
    @State private var showManual = false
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

                if let selected = store.selectedVideoForDownload {
                    Section(L10n.t("ВЫБРАННОЕ ВИДЕО", "SELECTED VIDEO")) {
                        videoRow(selected, sourceVariants: store.selectedVideoVariants)
                            .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                    }
                } else {
                    Section {
                        VStack(spacing: 10) {
                            Image(systemName: "play.rectangle")
                                .font(.system(size: 32, weight: .light))
                                .foregroundStyle(.secondary)
                            Text(L10n.t("Нажмите кнопку загрузки прямо на нужном видео или запустите поиск потоков", "Tap download on the video you want, or scan this page for streams"))
                                .font(ThemePalette.uiFont(13))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button {
                                Haptics.light()
                                store.listAllVideosCommand?()
                            } label: {
                                Label(L10n.t("Найти потоки на странице", "Find Streams on Page"), systemImage: "dot.radiowaves.left.and.right")
                                    .font(ThemePalette.uiFont(13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(settings.accentPalette.color))
                            }
                            .buttonStyle(LiquidPressStyle())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                    }
                }

                if !store.fallbackVideoStreams.isEmpty {
                    Section(L10n.t("НАЙДЕННЫЕ ПОТОКИ (\(store.fallbackVideoStreams.count))", "DETECTED STREAMS (\(store.fallbackVideoStreams.count))")) {
                        ForEach(store.fallbackVideoStreams) { item in
                            videoRow(item, sourceVariants: [])
                                .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                        }
                    }
                } else if store.selectedVideoForDownload != nil {
                    Section {
                        Button {
                            Haptics.light()
                            store.listAllVideosCommand?()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "magnifyingglass")
                                    .foregroundStyle(settings.accentPalette.color)
                                Text(L10n.t("Не то видео? Найти все потоки страницы", "Wrong video? Scan all page streams"))
                                    .font(ThemePalette.uiFont(13.5, weight: .medium))
                                    .foregroundStyle(ThemePalette.primaryText(highContrast: true))
                            }
                        }
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                    }
                }

                Section {
                    DisclosureGroup(L10n.t("По прямой ссылке", "Direct Link"), isExpanded: $showManual) {
                        HStack(spacing: 8) {
                            TextField("https://.../video.mp4 / .m3u8", text: $manualURL)
                                .keyboardType(.URL)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                            Button(L10n.t("Скачать", "Save")) {
                                let trimmed = manualURL.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard let url = URL(string: trimmed) else { return }
                                let fmt: VideoStreamFormat = trimmed.lowercased().contains(".m3u8") ? .hls : (trimmed.lowercased().contains(".webm") ? .webm : .mp4)
                                let item = DetectedVideoItem(id: trimmed, urlString: trimmed, title: store.activeTab?.title ?? "video", format: fmt, qualityHint: L10n.t("Оригинал", "Original"), pageHost: url.host ?? "")
                                store.selectedVideoForDownload = item
                                store.selectedVideoVariants = [item]
                                startDownload(item, variantURL: nil)
                                manualURL = ""
                            }
                            .fontWeight(.semibold)
                            .foregroundStyle(settings.accentPalette.color)
                            .disabled(manualURL.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        .padding(.top, 4)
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
            if let selected = store.selectedVideoForDownload, selected.format == .hls {
                loadHLSQualities(for: selected)
            }
        }
        .onChange(of: store.selectedVideoForDownload?.id) { _, _ in
            if let selected = store.selectedVideoForDownload, selected.format == .hls {
                loadHLSQualities(for: selected)
            }
        }
        .onDisappear {
            store.fallbackVideoStreams = []
        }
    }

    private func videoRow(_ item: DetectedVideoItem, sourceVariants: [DetectedVideoItem]) -> some View {
        let isActive = downloader.activeVideoIDs.contains(item.id)
        let pct = downloader.progressByID[item.id] ?? 0
        let status = downloader.statusByID[item.id]
        let isDRM = drmVideoIDs.contains(item.id)
        let hlsVariants = hlsVariantsByID[item.id] ?? []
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
                        .lineLimit(2)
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
                } else if !hlsVariants.isEmpty {
                    Menu {
                        ForEach(hlsVariants) { v in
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
                } else if sourceVariants.count > 1 {
                    Menu {
                        ForEach(Array(sourceVariants.enumerated()), id: \.element.id) { idx, sv in
                            Button {
                                startDownload(item, variantURL: sv.url)
                            } label: {
                                Label(
                                    sv.qualityHint.isEmpty ? "\(sv.format.rawValue) #\(idx + 1)" : "\(sv.qualityHint) • \(sv.format.rawValue)",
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
