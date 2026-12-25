import Foundation
import Combine
import SwiftUI
import WebKit

@MainActor
final class BrowserStore: ObservableObject {
    static let shared = BrowserStore()

    @Published var tabs: [TabItem] = []
    @Published var activeTabID: UUID?
    @Published var activeScope: TabScope = .regular
    @Published var favorites: [FavoriteItem] = []
    @Published var history: [HistoryEntry] = []
    @Published var vaultCollections: [VaultCollection] = []
    @Published var vaultTags: [VaultTag] = []

    // Live UI state for active web page
    @Published var isLoading: Bool = false
    @Published var loadProgress: Double = 0
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var isBarCollapsed: Bool = false
    @Published var addressInput: String = ""
    @Published var isEditingAddress: Bool = false
    @Published var showFindInPage: Bool = false
    @Published var findQuery: String = ""
    @Published var findStatusText: String = ""
    @Published var showVideoHUD: Bool = false
    @Published var videoLocked: Bool = false
    @Published var videoBrightnessBoost: Bool = false
    @Published var videoSpeed: Double = 1.0

    // Modals & sheets
    @Published var showTorSheet: Bool = false
    @Published var showBridgesSheet: Bool = false
    @Published var showTabsOverview: Bool = false
    @Published var showTabSearch: Bool = false
    @Published var showSettings: Bool = false
    @Published var showBookmarksSheet: Bool = false
    @Published var showAddFavoriteSheet: Bool = false
    @Published var editingFavorite: FavoriteItem?
    @Published var showPageMenu: Bool = false
    @Published var showPerSiteSheet: Bool = false
    @Published var showSiteSecurity: Bool = false
    @Published var showReaderMode: Bool = false
    @Published var readerTitle: String = ""
    @Published var readerBlocks: [String] = []
    @Published var showOCRTranslator: Bool = false
    @Published var ocrExtractedText: String = ""
    @Published var showOfflineArchive: Bool = false
    @Published var showQRScanner: Bool = false
    @Published var showDownloadsSheet: Bool = false
    @Published var showHistorySheet: Bool = false
    @Published var pendingExternalURL: URL?

    // Toast feedback
    @Published var toast: ToastMessage?
    private var toastTask: Task<Void, Never>?

    // Snapshots cache for tab switcher (in-memory only)
    @Published var tabSnapshots: [UUID: UIImage] = [:]

    // Weak command hooks to active WebView
    var reloadCommand: (() -> Void)?
    var stopCommand: (() -> Void)?
    var goBackCommand: (() -> Void)?
    var goForwardCommand: (() -> Void)?
    var navigateCommand: ((URL) -> Void)?
    var findCommand: ((String, Bool) -> Void)?
    var extractReaderCommand: ((@escaping (String, [String]) -> Void) -> Void)?
    var saveOfflineArchiveCommand: (() -> Void)?
    var extractImagesForOCRCommand: ((@escaping ([URL]) -> Void) -> Void)?
    var videoSeekCommand: ((Double) -> Void)?
    var videoSpeedCommand: ((Double) -> Void)?
    var videoPiPCommand: (() -> Void)?
    var toggleDarkCSSCommand: ((Bool) -> Void)?
    var clearFindCommand: (() -> Void)?

    // Isolated persistent datastore ID for Vault (`porno`) so comics keep login/chapter while isolated from regular tabs
    let vaultDataStoreUUID = UUID(uuidString: "D48B0A10-1234-4B9E-8F55-2026DA091000")!

    private let tabsKey = "DarkOnion.Tabs.v1"
    private let favoritesKey = "DarkOnion.Favorites.v1"
    private let historyKey = "DarkOnion.History.v1"
    private let collectionsKey = "DarkOnion.VaultCollections.v1"
    private let tagsKey = "DarkOnion.VaultTags.v1"

    private init() {
        loadAll()
        if favorites.isEmpty {
            seedDefaultFavorites()
        }
        if vaultCollections.isEmpty {
            vaultCollections = [
                VaultCollection(name: "Комиксы", icon: "book.pages.fill", colorHex: "60A5FA"),
                VaultCollection(name: "Видео", icon: "play.rectangle.fill", colorHex: "F87171"),
                VaultCollection(name: "Позже", icon: "bookmark.fill", colorHex: "FBBF24")
            ]
            saveCollections()
        }
        if vaultTags.isEmpty {
            vaultTags = VaultTag.defaults
            saveTags()
        }
        if tabs(for: .regular).isEmpty {
            let startTab = TabItem(scope: .regular, title: "DarkOnion", urlString: nil)
            tabs.append(startTab)
            activeTabID = startTab.id
        } else if activeTabID == nil || !tabs.contains(where: { $0.id == activeTabID }) {
            activeTabID = tabs(for: .regular).first?.id ?? tabs.first?.id
        }
        syncActiveAddress()
    }

    // MARK: - Computed Properties

    var activeTab: TabItem? {
        guard let activeTabID else { return tabs(for: activeScope).first }
        return tabs.first(where: { $0.id == activeTabID })
    }

    func tabs(for scope: TabScope) -> [TabItem] {
        tabs.filter { $0.scope == scope }
    }

    var regularTabCount: Int {
        tabs.filter { $0.scope == .regular }.count
    }

    var visibleBadgeCount: Int {
        switch activeScope {
        case .regular: return tabs(for: .regular).count
        case .incognito: return tabs(for: .incognito).count
        case .vault: return tabs(for: .vault).count
        }
    }

    // MARK: - Default Favorites (Approved 6 Tor Search Engines)

    private func seedDefaultFavorites() {
        favorites = SearchEngine.allCases.map { engine in
            FavoriteItem(
                title: engine.title,
                urlString: engine.homeURL.absoluteString,
                engineKey: engine.rawValue,
                iconSymbol: "globe",
                accentHex: "6B7280",
                isSystemPinned: true
            )
        }
        saveFavorites()
    }

    func addFavorite(title: String, urlString: String, symbol: String = "globe", accentHex: String = "6B7280") {
        let normalized = Self.normalizeURLString(urlString)
        guard !normalized.isEmpty else { return }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (URL(string: normalized)?.host ?? normalized)
            : title.trimmingCharacters(in: .whitespacesAndNewlines)
        favorites.append(FavoriteItem(title: name, urlString: normalized, iconSymbol: symbol, accentHex: accentHex))
        saveFavorites()
        showToast("Добавлено в Избранное", symbol: "star.fill", style: .success)
    }

    func updateFavorite(_ item: FavoriteItem) {
        guard let idx = favorites.firstIndex(where: { $0.id == item.id }) else { return }
        favorites[idx] = item
        saveFavorites()
        showToast("Сохранено", symbol: "checkmark.circle.fill", style: .success)
    }

    func deleteFavorite(_ item: FavoriteItem) {
        favorites.removeAll { $0.id == item.id }
        saveFavorites()
        showToast("Удалено из Избранного", symbol: "trash.fill", style: .info)
    }

    func resetDefaultFavorites() {
        seedDefaultFavorites()
        showToast("Поисковики Tor восстановлены", symbol: "arrow.counterclockwise", style: .success)
    }

    // MARK: - Tab Lifecycle

    @discardableResult
    func newTab(scope: TabScope? = nil, url: URL? = nil, makeActive: Bool = true, collectionID: UUID? = nil, mediaType: VaultMediaType = .auto) -> TabItem {
        let targetScope = scope ?? activeScope
        let tab = TabItem(
            scope: targetScope,
            title: url?.host ?? "DarkOnion",
            urlString: url?.absoluteString,
            desktopMode: AppSettings.shared.defaultDesktopMode,
            mediaType: mediaType,
            collectionID: collectionID
        )
        tabs.insert(tab, at: 0)
        if makeActive {
            activeScope = targetScope
            activeTabID = tab.id
            isBarCollapsed = false
            syncActiveAddress()
        }
        saveTabs()
        Haptics.light()
        return tab
    }

    func selectTab(_ tab: TabItem) {
        activeScope = tab.scope
        activeTabID = tab.id
        if let idx = tabs.firstIndex(where: { $0.id == tab.id }) {
            tabs[idx].lastAccessedAt = Date()
        }
        isBarCollapsed = false
        showTabsOverview = false
        syncActiveAddress()
        saveTabs()
        Haptics.selection()
    }

    func closeTab(_ tab: TabItem) {
        let wasActive = (tab.id == activeTabID)
        let tabScope = tab.scope
        tabSnapshots.removeValue(forKey: tab.id)
        tabs.removeAll { $0.id == tab.id }

        if wasActive {
            if let next = tabs.first(where: { $0.scope == tabScope }) {
                activeTabID = next.id
            } else if tabScope == .regular {
                let replacement = TabItem(scope: .regular, title: "DarkOnion", urlString: nil)
                tabs.append(replacement)
                activeTabID = replacement.id
            } else {
                activeScope = .regular
                activeTabID = tabs(for: .regular).first?.id
                if activeTabID == nil {
                    let replacement = TabItem(scope: .regular, title: "DarkOnion", urlString: nil)
                    tabs.append(replacement)
                    activeTabID = replacement.id
                }
            }
            syncActiveAddress()
        }
        saveTabs()
        Haptics.soft()
    }

    func closeAllTabs(in scope: TabScope) {
        let ids = Set(tabs.filter { $0.scope == scope }.map(\.id))
        for id in ids { tabSnapshots.removeValue(forKey: id) }
        tabs.removeAll { $0.scope == scope }
        if scope == .regular {
            let fresh = TabItem(scope: .regular, title: "DarkOnion", urlString: nil)
            tabs.append(fresh)
            activeScope = .regular
            activeTabID = fresh.id
        } else if activeScope == scope {
            activeScope = .regular
            activeTabID = tabs(for: .regular).first?.id
            if activeTabID == nil {
                let fresh = TabItem(scope: .regular, title: "DarkOnion", urlString: nil)
                tabs.append(fresh)
                activeTabID = fresh.id
            }
        }
        syncActiveAddress()
        saveTabs()
        showToast("Вкладки очищены", symbol: "trash.fill", style: .info)
    }

    func switchTabByOffset(_ offset: Int) {
        let list = tabs(for: activeScope)
        guard list.count > 1, let id = activeTabID, let idx = list.firstIndex(where: { $0.id == id }) else { return }
        let nextIdx = (idx + offset + list.count) % list.count
        selectTab(list[nextIdx])
    }

    // MARK: - Navigation & URL Resolution

    func openInput(_ rawInput: String, inNewTab: Bool = false) {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let targetURL = Self.resolveInputToURL(trimmed, defaultEngine: AppSettings.shared.defaultSearchEngine)
        isEditingAddress = false
        isBarCollapsed = false

        if inNewTab || activeTab == nil {
            newTab(scope: activeScope, url: targetURL, makeActive: true)
        } else if let idx = tabs.firstIndex(where: { $0.id == activeTabID }) {
            let hadURL = tabs[idx].urlString != nil
            tabs[idx].urlString = targetURL.absoluteString
            tabs[idx].title = targetURL.host ?? trimmed
            tabs[idx].lastAccessedAt = Date()
            addressInput = targetURL.absoluteString
            saveTabs()
            if hadURL {
                navigateCommand?(targetURL)
            }
        }
        Haptics.light()
    }

    func openHomePage() {
        guard let idx = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        tabs[idx].urlString = nil
        tabs[idx].title = "DarkOnion"
        canGoBack = false
        canGoForward = false
        isLoading = false
        loadProgress = 0
        addressInput = ""
        isBarCollapsed = false
        saveTabs()
    }

    func updateActiveTabMeta(url: URL?, title: String?) {
        guard let idx = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        if let url {
            tabs[idx].urlString = url.absoluteString
            if !isEditingAddress {
                addressInput = url.absoluteString
            }
        }
        if let title, !title.trimmingCharacters(in: .whitespaces).isEmpty {
            tabs[idx].title = title
        }
        tabs[idx].lastAccessedAt = Date()
        saveTabs()

        if let url, tabs[idx].scope == .regular, AppSettings.shared.saveHistory {
            recordHistory(title: tabs[idx].title, url: url)
        }
    }

    func toggleDesktopModeForActiveTab() {
        guard let idx = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        tabs[idx].desktopMode.toggle()
        let enabled = tabs[idx].desktopMode
        saveTabs()
        showToast(enabled ? "Версия для ПК включена" : "Мобильная версия", symbol: enabled ? "desktopcomputer" : "iphone", style: .info)
    }

    func sendActiveTabToVault(collectionID: UUID? = nil, mediaType: VaultMediaType = .auto) {
        guard let current = activeTab, let url = current.url else { return }
        let name = AppSettings.shared.effectiveVaultName
        newTab(scope: .vault, url: url, makeActive: false, collectionID: collectionID, mediaType: mediaType)
        showToast("Сохранено в «\(name)»", symbol: "lock.fill", style: .success)
    }

    func moveTabToVault(_ url: URL, title: String? = nil) {
        var tab = newTab(scope: .vault, url: url, makeActive: false)
        if let title, !title.isEmpty, let idx = tabs.firstIndex(where: { $0.id == tab.id }) {
            tabs[idx].title = title
            tab = tabs[idx]
            saveTabs()
        }
        let name = AppSettings.shared.effectiveVaultName
        showToast("Открыто в «\(name)»", symbol: "lock.shield.fill", style: .success)
    }

    func syncActiveAddress() {
        addressInput = activeTab?.urlString ?? ""
    }

    // MARK: - Vault Organizer Helpers (porno)

    func updateTab(_ tab: TabItem) {
        guard let idx = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        tabs[idx] = tab
        saveTabs()
    }

    func addVaultCollection(name: String, icon: String = "folder.fill", colorHex: String = "6B7280") {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        vaultCollections.append(VaultCollection(name: trimmed, icon: icon, colorHex: colorHex))
        saveCollections()
        Haptics.success()
    }

    func deleteVaultCollection(_ col: VaultCollection) {
        vaultCollections.removeAll { $0.id == col.id }
        for idx in tabs.indices where tabs[idx].collectionID == col.id {
            tabs[idx].collectionID = nil
        }
        saveCollections()
        saveTabs()
    }

    @discardableResult
    func removeDuplicateVaultTabs() -> Int {
        var seen = Set<String>()
        var removed = 0
        tabs.removeAll { tab in
            guard tab.scope == .vault, let key = tab.urlString?.lowercased(), !key.isEmpty else { return false }
            if seen.contains(key) {
                tabSnapshots.removeValue(forKey: tab.id)
                removed += 1
                return true
            }
            seen.insert(key)
            return false
        }
        if removed > 0 {
            saveTabs()
            showToast("Удалено дубликатов: \(removed)", symbol: "sparkles", style: .success)
        } else {
            showToast("Дубликатов не найдено", symbol: "checkmark.circle", style: .info)
        }
        return removed
    }

    func filteredVaultTabs(
        filter: VaultFilter,
        collectionID: UUID?,
        sort: VaultSortOrder,
        query: String
    ) -> [TabItem] {
        var list = tabs.filter { $0.scope == .vault }

        if let collectionID {
            list = list.filter { $0.collectionID == collectionID }
        }
        switch filter {
        case .all: break
        case .comics: list = list.filter { $0.resolvedMediaType == .comic }
        case .videos: list = list.filter { $0.resolvedMediaType == .video }
        case .favorites: list = list.filter { $0.isFavoriteInVault }
        }

        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter {
                $0.title.lowercased().contains(q) ||
                ($0.urlString?.lowercased().contains(q) ?? false) ||
                $0.note.lowercased().contains(q)
            }
        }

        switch sort {
        case .recent:
            list.sort { ($0.isPinned ? 0 : 1, -$0.lastAccessedAt.timeIntervalSince1970) < ($1.isPinned ? 0 : 1, -$1.lastAccessedAt.timeIntervalSince1970) }
        case .title:
            list.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .domain:
            list.sort { $0.hostDisplay.localizedCaseInsensitiveCompare($1.hostDisplay) == .orderedAscending }
        case .pinnedFirst:
            list.sort {
                if $0.isPinned != $1.isPinned { return $0.isPinned }
                return $0.lastAccessedAt > $1.lastAccessedAt
            }
        }
        return list
    }

    // MARK: - History & Privacy Wipe

    private func recordHistory(title: String, url: URL) {
        let str = url.absoluteString
        if history.first?.urlString == str { return }
        history.insert(HistoryEntry(title: title, urlString: str), at: 0)
        if history.count > 250 {
            history.removeLast(history.count - 250)
        }
        saveHistory()
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
        showToast("История очищена", symbol: "clock.arrow.circlepath", style: .success)
    }

    func wipeAllBrowsingData(includeVault: Bool = false) async {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast)
        if includeVault {
            let store = WKWebsiteDataStore(forIdentifier: vaultDataStoreUUID)
            await store.removeData(ofTypes: types, modifiedSince: .distantPast)
            closeAllTabs(in: .vault)
        }
        closeAllTabs(in: .incognito)
        clearHistory()
        AppSettings.shared.totalBlockedTrackers = 0
        showToast(includeVault ? "Все данные полностью удалены" : "Кэш, cookies и история очищены", symbol: "shield.slash.fill", style: .success)
    }

    func wipeVaultCookiesOnly() async {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let store = WKWebsiteDataStore(forIdentifier: vaultDataStoreUUID)
        await store.removeData(ofTypes: types, modifiedSince: .distantPast)
        showToast("Cookies папки очищены", symbol: "sparkles", style: .success)
    }

    // MARK: - Toast Helper

    func showToast(_ text: String, symbol: String = "info.circle.fill", style: ToastStyle = .info) {
        toastTask?.cancel()
        withAnimation(Motion.snappy(reduced: AppSettings.shared.reducedMotionOverride)) {
            toast = ToastMessage(text: text, systemImage: symbol, style: style)
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.snappy()) {
                self?.toast = nil
            }
        }
    }

    // MARK: - URL Parsing

    static func resolveInputToURL(_ raw: String, defaultEngine: SearchEngine) -> URL {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = URL(string: s), let scheme = direct.scheme?.lowercased(), ["http", "https"].contains(scheme), direct.host != nil {
            return direct
        }
        if s.contains(" ") || !s.contains(".") {
            return defaultEngine.searchURL(for: s)
        }
        let lower = s.lowercased()
        let prefix = lower.contains(".onion") ? "http://" : "https://"
        if let url = URL(string: prefix + s), url.host != nil {
            return url
        }
        return defaultEngine.searchURL(for: s)
    }

    static func normalizeURLString(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }
        if s.lowercased().hasPrefix("http://") || s.lowercased().hasPrefix("https://") {
            return s
        }
        return (s.lowercased().contains(".onion") ? "http://" : "https://") + s
    }

    // MARK: - Multi-Tags & Panic Gesture

    func addVaultTag(name: String, colorHex: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        vaultTags.append(VaultTag(name: trimmed, colorHex: colorHex))
        saveTags()
        Haptics.success()
    }

    func deleteVaultTag(_ tag: VaultTag) {
        vaultTags.removeAll { $0.id == tag.id }
        for idx in tabs.indices {
            tabs[idx].tagIDs.removeAll { $0 == tag.id }
        }
        saveTags()
        saveTabs()
    }

    func toggleTag(_ tagID: UUID, on tabID: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == tabID }) else { return }
        if tabs[idx].tagIDs.contains(tagID) {
            tabs[idx].tagIDs.removeAll { $0 == tagID }
        } else {
            tabs[idx].tagIDs.append(tagID)
        }
        saveTabs()
        Haptics.selection()
    }

    func triggerPanicAction() {
        VaultAuthManager.shared.lock()
        showTabsOverview = false
        showPageMenu = false
        showSettings = false
        showTorSheet = false
        activeScope = .regular
        if let clean = tabs(for: .regular).first(where: { $0.urlString == nil }) {
            activeTabID = clean.id
        } else {
            let fresh = TabItem(scope: .regular, title: "DarkOnion", urlString: nil)
            tabs.insert(fresh, at: 0)
            activeTabID = fresh.id
        }
        syncActiveAddress()
        saveTabs()
        if TorManager.shared.phase.isConnected {
            TorManager.shared.requestNewCircuit()
        }
        Haptics.warning()
        showToast(L10n.t("Защита активирована", "Panic shield activated"), symbol: "shield.slash.fill", style: .warning)
    }

    // MARK: - Persistence

    private func loadAll() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: tabsKey), let decoded = try? JSONDecoder().decode([TabItem].self, from: data) {
            if AppSettings.shared.restoreLastSession {
                tabs = decoded.filter { $0.scope != .incognito }
            } else {
                tabs = decoded.filter { $0.scope == .vault }
            }
        }
        if let data = d.data(forKey: favoritesKey), let decoded = try? JSONDecoder().decode([FavoriteItem].self, from: data) {
            favorites = decoded
        }
        if let data = d.data(forKey: historyKey), let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
            history = decoded
        }
        if let data = d.data(forKey: collectionsKey), let decoded = try? JSONDecoder().decode([VaultCollection].self, from: data) {
            vaultCollections = decoded
        }
        if let data = d.data(forKey: tagsKey), let decoded = try? JSONDecoder().decode([VaultTag].self, from: data) {
            vaultTags = decoded
        }
    }

    private func saveTags() {
        if let data = try? JSONEncoder().encode(vaultTags) {
            UserDefaults.standard.set(data, forKey: tagsKey)
        }
    }

    private func saveTabs() {
        let persistable = tabs.filter { $0.scope != .incognito }
        if let data = try? JSONEncoder().encode(persistable) {
            UserDefaults.standard.set(data, forKey: tabsKey)
        }
    }

    private func saveFavorites() {
        if let data = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(data, forKey: favoritesKey)
        }
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    private func saveCollections() {
        if let data = try? JSONEncoder().encode(vaultCollections) {
            UserDefaults.standard.set(data, forKey: collectionsKey)
        }
    }
}
