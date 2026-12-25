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
                                        ? [Color(hex: "2DD4BF"), Color(hex: "0F766E")]
                                        : [Color(hex: "6366F1"), Color(hex: "4338CA")],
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
    @State private var originalBrightness: CGFloat = UIScreen.main.brightness
    private let speeds: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0]

    var body: some View {
        HStack(spacing: 12) {
            if store.videoLocked {
                Button {
                    store.videoLocked = false
                    Haptics.medium()
                } label: {
                    Label(L10n.t("Разблокировать экран", "Unlock Screen"), systemImage: "lock.open.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
            } else {
                Button { store.videoSeekCommand?(-10); Haptics.light() } label: {
                    Image(systemName: "gobackward.10").font(.system(size: 18)).foregroundStyle(.white)
                }
                Menu {
                    ForEach(speeds, id: \.self) { sp in
                        Button("\(String(format: "%g", sp))×") {
                            store.videoSpeed = sp
                            store.videoSpeedCommand?(sp)
                            Haptics.selection()
                        }
                    }
                } label: {
                    Text("\(String(format: "%g", store.videoSpeed))×")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.18)))
                }
                Button { store.videoSeekCommand?(10); Haptics.light() } label: {
                    Image(systemName: "goforward.10").font(.system(size: 18)).foregroundStyle(.white)
                }
                Button { store.videoPiPCommand?(); Haptics.light() } label: {
                    Image(systemName: "pip.enter").font(.system(size: 16)).foregroundStyle(.white)
                }
                Button {
                    if store.videoBrightnessBoost {
                        UIScreen.main.brightness = originalBrightness
                    } else {
                        originalBrightness = UIScreen.main.brightness
                        UIScreen.main.brightness = 1.0
                    }
                    store.videoBrightnessBoost.toggle()
                    Haptics.selection()
                } label: {
                    Image(systemName: store.videoBrightnessBoost ? "sun.max.fill" : "sun.max")
                        .font(.system(size: 16))
                        .foregroundStyle(store.videoBrightnessBoost ? Color(hex: "FBBF24") : .white)
                }
                Button { store.videoLocked = true; Haptics.medium() } label: {
                    Image(systemName: "lock.fill").font(.system(size: 15)).foregroundStyle(.white)
                }
                Button {
                    if store.videoBrightnessBoost {
                        UIScreen.main.brightness = originalBrightness
                        store.videoBrightnessBoost = false
                    }
                    store.showVideoHUD = false
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(.white.opacity(0.65))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background {
            LiquidGlassBackground(shape: Capsule(), tintOpacity: 0.84, interactive: true)
        }
        .onDisappear {
            if store.videoBrightnessBoost {
                UIScreen.main.brightness = originalBrightness
                store.videoBrightnessBoost = false
            }
        }
    }
}
