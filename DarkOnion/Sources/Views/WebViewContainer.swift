import SwiftUI
import WebKit
import UIKit

// MARK: - Pooled WKWebView Container (iOS 17+ SOCKS5 proxyConfigurations + Zero-Lag Tab Pool)

struct WebViewContainer: UIViewRepresentable {
    let tab: TabItem
    let url: URL
    let proxyGeneration: UUID
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @ObservedObject var settings: AppSettings

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = buildWebView(coordinator: context.coordinator)
        context.coordinator.currentTabID = tab.id
        context.coordinator.currentProxyGeneration = proxyGeneration
        context.coordinator.lastLoadedURL = url
        context.coordinator.lastDarkCSSState = settings.forceDarkWebsites
        context.coordinator.lastDesktopState = tab.desktopMode
        context.coordinator.attachHandlers(to: webView)
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.currentTabID != tab.id {
            context.coordinator.currentTabID = tab.id
            context.coordinator.lastLoadedURL = url
            if webView.url?.absoluteString != url.absoluteString {
                webView.load(URLRequest(url: url))
            }
        }
        if context.coordinator.lastDesktopState != tab.desktopMode {
            context.coordinator.lastDesktopState = tab.desktopMode
            webView.customUserAgent = Self.userAgent(desktop: tab.desktopMode, randomize: settings.randomizeUserAgent)
            webView.reload()
        }
        if context.coordinator.lastDarkCSSState != settings.forceDarkWebsites {
            context.coordinator.lastDarkCSSState = settings.forceDarkWebsites
            context.coordinator.applyDarkCSS(on: webView, enabled: settings.forceDarkWebsites)
        }
        webView.scrollView.refreshControl?.isEnabled = settings.pullToRefreshEnabled
        context.coordinator.attachHandlers(to: webView)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "darkOnionStats")
        webView.stopLoading()
    }

    private func buildWebView(coordinator: Coordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true

        // Isolated data store per scope — critical for privacy & Tor proxy binding
        let dataStore: WKWebsiteDataStore
        switch tab.scope {
        case .incognito:
            dataStore = WKWebsiteDataStore.nonPersistent()
        case .vault:
            dataStore = settings.vaultPersistCookies
                ? WKWebsiteDataStore(forIdentifier: store.vaultDataStoreUUID)
                : WKWebsiteDataStore.nonPersistent()
        case .regular:
            dataStore = WKWebsiteDataStore.default()
        }

        // Apply SOCKS5 ProxyConfiguration (Tor or user's custom SOCKS5)
        if let proxyCfg = tor.activeProxyConfiguration {
            dataStore.proxyConfigurations = [proxyCfg]
        } else {
            dataStore.proxyConfigurations = []
        }
        config.websiteDataStore = dataStore

        // Security level (JS toggle + popup control)
        let pagePrefs = WKWebpagePreferences()
        pagePrefs.allowsContentJavaScript = (settings.securityLevel != .paranoid)
        pagePrefs.preferredContentMode = tab.desktopMode ? .desktop : .mobile
        config.defaultWebpagePreferences = pagePrefs
        config.preferences.javaScriptCanOpenWindowsAutomatically = !settings.blockPopups

        // Content blocker + scripts (weak message handler prevents retain cycle)
        let ucc = WKUserContentController()
        ucc.add(WeakScriptMessageHandler(coordinator), name: "darkOnionStats")
        ucc.addUserScript(WKUserScript(
            source: ContentBlockerService.trackerCounterScriptSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
        if settings.forceDarkWebsites {
            ucc.addUserScript(WKUserScript(
                source: ContentBlockerService.forceDarkOLEDUserScriptSource(dimmer: settings.comicBrightnessDimmer),
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            ))
        }
        if settings.contentBlockerEnabled, let list = ContentBlockerService.shared.compiledRuleList {
            ucc.add(list)
        }
        config.userContentController = ucc

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.isOpaque = false
        webView.backgroundColor = settings.pureOLEDBlack ? .black : UIColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1)
        webView.scrollView.backgroundColor = webView.backgroundColor
        webView.scrollView.indicatorStyle = .white
        webView.scrollView.delegate = coordinator
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        webView.scrollView.contentInset.bottom = 86
        webView.scrollView.verticalScrollIndicatorInsets.bottom = 86
        webView.customUserAgent = Self.userAgent(desktop: tab.desktopMode, randomize: settings.randomizeUserAgent)

        let refresh = UIRefreshControl()
        refresh.tintColor = UIColor.white.withAlphaComponent(0.8)
        refresh.addTarget(coordinator, action: #selector(Coordinator.handlePullToRefresh(_:)), for: .valueChanged)
        refresh.isEnabled = settings.pullToRefreshEnabled
        webView.scrollView.refreshControl = refresh

        coordinator.observe(webView)
        return webView
    }

    static func userAgent(desktop: Bool, randomize: Bool) -> String {
        if desktop {
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
        }
        if randomize {
            return "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        }
        return "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1"
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate, UIScrollViewDelegate {
        var parent: WebViewContainer
        var currentTabID: UUID?
        var currentProxyGeneration: UUID?
        var lastLoadedURL: URL?
        var lastDarkCSSState: Bool = false
        var lastDesktopState: Bool = false

        private var progressObs: NSKeyValueObservation?
        private var titleObs: NSKeyValueObservation?
        private var backObs: NSKeyValueObservation?
        private var forwardObs: NSKeyValueObservation?
        private var loadingObs: NSKeyValueObservation?
        private var lastScrollOffsetY: CGFloat = 0
        private var activeDownloads: [ObjectIdentifier: UUID] = [:]

        init(_ parent: WebViewContainer) {
            self.parent = parent
        }

        func observe(_ webView: WKWebView) {
            progressObs = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor in self?.parent.store.loadProgress = wv.estimatedProgress }
            }
            loadingObs = webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor in self?.parent.store.isLoading = wv.isLoading }
            }
            backObs = webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor in self?.parent.store.canGoBack = wv.canGoBack }
            }
            forwardObs = webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor in self?.parent.store.canGoForward = wv.canGoForward }
            }
            titleObs = webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor in
                    self?.parent.store.updateActiveTabMeta(url: wv.url, title: wv.title)
                }
            }
        }

        func attachHandlers(to webView: WKWebView) {
            let store = parent.store
            store.reloadCommand = { [weak webView] in webView?.reload() }
            store.stopCommand = { [weak webView] in webView?.stopLoading() }
            store.goBackCommand = { [weak webView] in webView?.goBack() }
            store.goForwardCommand = { [weak webView] in webView?.goForward() }
            store.navigateCommand = { [weak webView] url in webView?.load(URLRequest(url: url)) }
            store.toggleDarkCSSCommand = { [weak self, weak webView] enabled in
                guard let webView else { return }
                self?.applyDarkCSS(on: webView, enabled: enabled)
            }
            store.findCommand = { [weak webView, weak store] query, forward in
                guard let webView, !query.isEmpty else { return }
                let cfg = WKFindConfiguration()
                cfg.caseSensitive = false
                cfg.backwards = !forward
                cfg.wraps = true
                webView.find(query, configuration: cfg) { result in
                    Task { @MainActor in
                        store?.findStatusText = result.matchFound ? "Найдено" : "Не найдено"
                    }
                }
            }
            store.clearFindCommand = { [weak store] in
                store?.findStatusText = ""
            }
            store.extractReaderCommand = { [weak webView] callback in
                webView?.evaluateJavaScript(ContentBlockerService.readerModeExtractScript) { raw, _ in
                    guard let jsonStr = raw as? String,
                          let data = jsonStr.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                        callback("Режим чтения", ["Не удалось извлечь текст со страницы."])
                        return
                    }
                    let title = (obj["title"] as? String) ?? "Статья"
                    let blocks = (obj["blocks"] as? [String]) ?? []
                    callback(title, blocks)
                }
            }
        }

        func applyDarkCSS(on webView: WKWebView, enabled: Bool) {
            if enabled {
                let script = ContentBlockerService.forceDarkOLEDUserScriptSource(dimmer: parent.settings.comicBrightnessDimmer)
                webView.evaluateJavaScript(script, completionHandler: nil)
            } else {
                webView.evaluateJavaScript("var el = document.getElementById('darkonion-oled-style'); if (el) el.remove();", completionHandler: nil)
            }
        }

        @objc func handlePullToRefresh(_ sender: UIRefreshControl) {
            Task { @MainActor in Haptics.light() }
            parent.store.reloadCommand?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                sender.endRefreshing()
            }
        }

        // MARK: Scroll Collapse

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard parent.settings.autoHideBarOnScroll, !parent.store.isEditingAddress else { return }
            let y = scrollView.contentOffset.y
            let delta = y - lastScrollOffsetY
            lastScrollOffsetY = y
            guard y > 40 else {
                if parent.store.isBarCollapsed {
                    withAnimation(Motion.snappy()) { parent.store.isBarCollapsed = false }
                }
                return
            }
            if delta > 14, !parent.store.isBarCollapsed {
                withAnimation(Motion.snappy()) { parent.store.isBarCollapsed = true }
            } else if delta < -10, parent.store.isBarCollapsed {
                withAnimation(Motion.snappy()) { parent.store.isBarCollapsed = false }
            }
        }

        // MARK: Script Message (Live Blocked Tracker Count)

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "darkOnionStats",
               let dict = message.body as? [String: Any],
               let count = dict["blocked"] as? Int {
                Task { @MainActor in
                    self.parent.settings.totalBlockedTrackers += count
                }
            }
        }

        // MARK: Navigation Policy & Downloads

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            let scheme = url.scheme?.lowercased() ?? ""
            if ["http", "https", "about", "blob", "data"].contains(scheme) {
                decisionHandler(.allow)
                return
            }
            // Protect against silent jumps to App Store or external apps
            if parent.settings.confirmExternalApps {
                Task { @MainActor in
                    self.parent.store.pendingExternalURL = url
                }
            } else {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if let http = navigationResponse.response as? HTTPURLResponse,
               let disp = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased(),
               disp.contains("attachment") {
                decisionHandler(.download)
                return
            }
            if !navigationResponse.canShowMIMEType {
                decisionHandler(.download)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                self.parent.store.updateActiveTabMeta(url: webView.url, title: webView.title)
                if self.parent.settings.forceDarkWebsites {
                    self.applyDarkCSS(on: webView, enabled: true)
                }
                // Capture lightweight thumbnail for regular tabs only (skip heavy snapshots if vault has blur on)
                if let tabID = self.currentTabID,
                   !(self.parent.tab.scope == .vault && self.parent.settings.vaultBlurPreviews) {
                    let snapCfg = WKSnapshotConfiguration()
                    snapCfg.snapshotWidth = 260
                    webView.takeSnapshot(with: snapCfg) { image, _ in
                        if let image {
                            Task { @MainActor in
                                self.parent.store.tabSnapshots[tabID] = image
                            }
                        }
                    }
                }
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let ns = error as NSError
            guard ns.code != NSURLErrorCancelled else { return }
            Task { @MainActor in
                self.parent.store.showToast("Ошибка загрузки: \(ns.localizedDescription)", symbol: "exclamationmark.triangle.fill", style: .warning)
            }
        }

        // MARK: WKUIDelegate (Popups & Context Menus)

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            guard navigationAction.targetFrame == nil, let url = navigationAction.request.url else { return nil }
            Task { @MainActor in
                self.parent.store.newTab(scope: self.parent.tab.scope, url: url, makeActive: true)
            }
            return nil
        }

        func webView(_ webView: WKWebView, contextMenuConfigurationForElement elementInfo: WKContextMenuElementInfo, completionHandler: @escaping (UIContextMenuConfiguration?) -> Void) {
            guard let linkURL = elementInfo.linkURL else {
                completionHandler(nil)
                return
            }
            let cfg = UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
                let openTab = UIAction(title: "В новой вкладке", image: UIImage(systemName: "plus.square.on.square")) { _ in
                    Task { @MainActor in
                        self.parent.store.newTab(scope: self.parent.tab.scope, url: linkURL, makeActive: false)
                        self.parent.store.showToast("Открыто в фоне", symbol: "square.on.square", style: .info)
                    }
                }
                let openVault = UIAction(title: "В папку «\(AppSettings.shared.effectiveVaultName)»", image: UIImage(systemName: "lock.fill")) { _ in
                    Task { @MainActor in
                        self.parent.store.moveTabToVault(linkURL)
                    }
                }
                let copy = UIAction(title: "Скопировать ссылку", image: UIImage(systemName: "doc.on.doc")) { _ in
                    UIPasteboard.general.string = linkURL.absoluteString
                    Task { @MainActor in Haptics.light() }
                }
                return UIMenu(title: linkURL.host ?? "Ссылка", children: [openTab, openVault, copy])
            }
            completionHandler(cfg)
        }

        // MARK: WKDownloadDelegate

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            let unique = DownloadsManager.shared.uniqueFilename(preferred: suggestedFilename)
            let dest = DownloadsManager.shared.downloadsDirectory.appendingPathComponent(unique)
            let id = DownloadsManager.shared.registerInProgress(filename: unique, sourceURL: response.url?.absoluteString ?? "")
            activeDownloads[ObjectIdentifier(download)] = id
            completionHandler(dest)
        }

        func downloadDidFinish(_ download: WKDownload) {
            guard let id = activeDownloads.removeValue(forKey: ObjectIdentifier(download)),
                  let item = DownloadsManager.shared.items.first(where: { $0.id == id }) else { return }
            let path = DownloadsManager.shared.fileURL(for: item)
            let size = (try? FileManager.default.attributesOfItem(atPath: path.path)[.size] as? Int64) ?? 0
            DownloadsManager.shared.markDone(id: id, size: size)
            Task { @MainActor in
                self.parent.store.showToast("Загружено: \(item.filename)", symbol: "arrow.down.circle.fill", style: .success)
            }
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            guard let id = activeDownloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
            DownloadsManager.shared.markFailed(id: id, message: error.localizedDescription)
        }

        deinit {
            progressObs?.invalidate()
            titleObs?.invalidate()
            backObs?.invalidate()
            forwardObs?.invalidate()
            loadingObs?.invalidate()
        }
    }
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}
