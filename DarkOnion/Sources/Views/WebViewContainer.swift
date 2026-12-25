import SwiftUI
import WebKit
import UIKit

struct WebViewContainer: UIViewRepresentable {
    let tab: TabItem
    let url: URL
    let proxyGeneration: UUID
    @ObservedObject var store: BrowserStore
    @ObservedObject var tor: TorManager
    @ObservedObject var settings: AppSettings

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let webView = buildWebView(coordinator: context.coordinator)
        context.coordinator.currentTabID = tab.id
        context.coordinator.lastDesktopState = tab.desktopMode
        context.coordinator.lastDarkCSSState = settings.preference(for: url.host).forceDarkCSS ?? settings.forceDarkWebsites
        context.coordinator.attachHandlers(to: webView)
        if url.isFileURL {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.currentTabID != tab.id {
            context.coordinator.currentTabID = tab.id
            if webView.url?.absoluteString != url.absoluteString {
                if url.isFileURL {
                    webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
                } else {
                    webView.load(URLRequest(url: url))
                }
            }
        }
        let pref = settings.preference(for: url.host)
        let desktop = pref.desktopMode ?? tab.desktopMode
        if context.coordinator.lastDesktopState != desktop {
            context.coordinator.lastDesktopState = desktop
            webView.customUserAgent = Self.userAgent(desktop: desktop, randomize: settings.randomizeUserAgent)
            webView.reload()
        }
        let darkOn = pref.forceDarkCSS ?? settings.forceDarkWebsites
        if context.coordinator.lastDarkCSSState != darkOn {
            context.coordinator.lastDarkCSSState = darkOn
            context.coordinator.applyDarkCSS(on: webView, enabled: darkOn)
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

        let dataStore: WKWebsiteDataStore
        switch tab.scope {
        case .incognito: dataStore = WKWebsiteDataStore.nonPersistent()
        case .vault:
            dataStore = settings.vaultPersistCookies
                ? WKWebsiteDataStore(forIdentifier: store.vaultDataStoreUUID)
                : WKWebsiteDataStore.nonPersistent()
        case .regular: dataStore = WKWebsiteDataStore.default()
        }

        if let proxyCfg = tor.activeProxyConfiguration {
            dataStore.proxyConfigurations = [proxyCfg]
        } else {
            dataStore.proxyConfigurations = []
        }
        config.websiteDataStore = dataStore

        let pref = settings.preference(for: url.host)
        let desktop = pref.desktopMode ?? tab.desktopMode
        let allowJS = (settings.securityLevel != .paranoid) && pref.allowJavaScript
        let effectiveAdBlock = pref.adBlockOverride ?? settings.adBlockMode
        let effectiveCookie = pref.cookieModeOverride ?? settings.cookieBannerMode
        let darkOn = pref.forceDarkCSS ?? settings.forceDarkWebsites

        let pagePrefs = WKWebpagePreferences()
        pagePrefs.allowsContentJavaScript = allowJS
        pagePrefs.preferredContentMode = desktop ? .desktop : .mobile
        config.defaultWebpagePreferences = pagePrefs
        config.preferences.javaScriptCanOpenWindowsAutomatically = !settings.blockPopups && effectiveAdBlock != .premium

        let ucc = WKUserContentController()
        ucc.add(WeakScriptMessageHandler(coordinator), name: "darkOnionStats")
        ucc.addUserScript(WKUserScript(source: ContentBlockerService.trackerCounterScriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        if settings.antiRedirectEnabled && pref.antiRedirectEnabled {
            ucc.addUserScript(WKUserScript(source: ContentBlockerService.antiRedirectScriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        if effectiveCookie != .off {
            ucc.addUserScript(WKUserScript(source: ContentBlockerService.cookieBannerScriptSource(mode: effectiveCookie), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        if settings.videoHUDEnabled {
            ucc.addUserScript(WKUserScript(source: ContentBlockerService.videoEnhancerScriptSource, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        }
        if darkOn {
            ucc.addUserScript(WKUserScript(source: ContentBlockerService.forceDarkOLEDUserScriptSource(dimmer: settings.comicBrightnessDimmer), injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        if effectiveAdBlock != .off {
            if let cached = ContentBlockerService.shared.cachedRuleList(mode: effectiveAdBlock) {
                ucc.add(cached)
            } else {
                Task { @MainActor in
                    if let list = await ContentBlockerService.shared.loadRuleList(mode: effectiveAdBlock) {
                        ucc.add(list)
                    }
                }
            }
        }
        config.userContentController = ucc

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.isOpaque = false
        let bg = ThemePalette.isLight ? UIColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1) : (settings.pureOLEDBlack ? .black : UIColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1))
        webView.backgroundColor = bg
        webView.scrollView.backgroundColor = bg
        webView.scrollView.indicatorStyle = ThemePalette.isLight ? .black : .white
        webView.scrollView.delegate = coordinator
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        webView.scrollView.contentInset.bottom = 90
        webView.scrollView.verticalScrollIndicatorInsets.bottom = 90
        webView.customUserAgent = Self.userAgent(desktop: desktop, randomize: settings.randomizeUserAgent)

        let refresh = UIRefreshControl()
        refresh.tintColor = ThemePalette.isLight ? .darkGray : UIColor.white.withAlphaComponent(0.8)
        refresh.addTarget(coordinator, action: #selector(Coordinator.handlePullToRefresh(_:)), for: .valueChanged)
        refresh.isEnabled = settings.pullToRefreshEnabled
        webView.scrollView.refreshControl = refresh

        coordinator.observe(webView)
        return webView
    }

    static func userAgent(desktop: Bool, randomize: Bool) -> String {
        if desktop { return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15" }
        if randomize { return "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1" }
        return "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1"
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate, UIScrollViewDelegate {
        var parent: WebViewContainer
        var currentTabID: UUID?
        var lastDarkCSSState = false
        var lastDesktopState = false
        private var progressObs: NSKeyValueObservation?
        private var titleObs: NSKeyValueObservation?
        private var backObs: NSKeyValueObservation?
        private var forwardObs: NSKeyValueObservation?
        private var loadingObs: NSKeyValueObservation?
        private var lastScrollOffsetY: CGFloat = 0
        private var activeDownloads: [ObjectIdentifier: UUID] = [:]

        init(_ parent: WebViewContainer) { self.parent = parent }

        func observe(_ webView: WKWebView) {
            progressObs = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in Task { @MainActor in self?.parent.store.loadProgress = wv.estimatedProgress } }
            loadingObs = webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in Task { @MainActor in self?.parent.store.isLoading = wv.isLoading } }
            backObs = webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in Task { @MainActor in self?.parent.store.canGoBack = wv.canGoBack } }
            forwardObs = webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in Task { @MainActor in self?.parent.store.canGoForward = wv.canGoForward } }
            titleObs = webView.observe(\.title, options: [.new]) { [weak self] wv, _ in Task { @MainActor in self?.parent.store.updateActiveTabMeta(url: wv.url, title: wv.title) } }
        }

        func attachHandlers(to webView: WKWebView) {
            let store = parent.store
            store.reloadCommand = { [weak webView] in webView?.reload() }
            store.stopCommand = { [weak webView] in webView?.stopLoading() }
            store.goBackCommand = { [weak webView] in webView?.goBack() }
            store.goForwardCommand = { [weak webView] in webView?.goForward() }
            store.navigateCommand = { [weak webView] url in webView?.load(URLRequest(url: url)) }
            store.toggleDarkCSSCommand = { [weak self, weak webView] on in guard let webView else { return }; self?.applyDarkCSS(on: webView, enabled: on) }
            store.videoSeekCommand = { [weak webView] delta in webView?.evaluateJavaScript("window.__darkOnionSeek && window.__darkOnionSeek(\(delta));", completionHandler: nil) }
            store.videoSpeedCommand = { [weak webView] rate in webView?.evaluateJavaScript("window.__darkOnionSetSpeed && window.__darkOnionSetSpeed(\(rate));", completionHandler: nil) }
            store.videoPiPCommand = { [weak webView] in webView?.evaluateJavaScript("window.__darkOnionTogglePiP && window.__darkOnionTogglePiP();", completionHandler: nil) }
            store.saveOfflineArchiveCommand = { [weak webView, weak store] in
                guard let webView, let store else { return }
                let pageTitle = webView.title ?? "Страница"
                let srcURL = webView.url?.absoluteString ?? ""
                webView.createWebArchiveData { result in
                    Task { @MainActor in
                        switch result {
                        case .success(let data):
                            OfflineArchiveManager.shared.saveWebArchive(data: data, title: pageTitle, sourceURL: srcURL)
                            store.showToast(L10n.t("Сохранено оффлайн", "Saved offline"), symbol: "arrow.down.doc.fill", style: .success)
                        case .failure:
                            store.showToast(L10n.t("Не удалось сохранить страницу", "Failed to save page"), symbol: "exclamationmark.triangle", style: .warning)
                        }
                    }
                }
            }
            store.extractImagesForOCRCommand = { [weak webView] callback in
                let js = "Array.from(document.querySelectorAll('img')).map(i => i.currentSrc || i.src).filter(u => u && u.startsWith('http')).slice(0, 6)"
                webView?.evaluateJavaScript(js) { raw, _ in
                    let strs = (raw as? [String]) ?? []
                    callback(strs.compactMap(URL.init(string:)))
                }
            }
            store.findCommand = { [weak webView, weak store] query, forward in
                guard let webView, !query.isEmpty else { return }
                let cfg = WKFindConfiguration(); cfg.caseSensitive = false; cfg.backwards = !forward; cfg.wraps = true
                webView.find(query, configuration: cfg) { result in
                    Task { @MainActor in store?.findStatusText = result.matchFound ? L10n.t("Найдено", "Found") : L10n.t("Нет", "None") }
                }
            }
            store.clearFindCommand = { [weak store] in store?.findStatusText = "" }
            store.extractReaderCommand = { [weak webView] callback in
                webView?.evaluateJavaScript(ContentBlockerService.readerModeExtractScript) { raw, _ in
                    guard let jsonStr = raw as? String, let data = jsonStr.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                        callback("Чтение", ["Не удалось извлечь текст."]); return
                    }
                    callback((obj["title"] as? String) ?? "Статья", (obj["blocks"] as? [String]) ?? [])
                }
            }
        }

        func applyDarkCSS(on webView: WKWebView, enabled: Bool) {
            if enabled {
                webView.evaluateJavaScript(ContentBlockerService.forceDarkOLEDUserScriptSource(dimmer: parent.settings.comicBrightnessDimmer), completionHandler: nil)
            } else {
                webView.evaluateJavaScript("var el=document.getElementById('darkonion-oled-style'); if(el) el.remove();", completionHandler: nil)
            }
        }

        @objc func handlePullToRefresh(_ sender: UIRefreshControl) {
            Task { @MainActor in Haptics.light() }
            parent.store.reloadCommand?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { sender.endRefreshing() }
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard parent.settings.autoHideBarOnScroll, !parent.store.isEditingAddress else { return }
            let y = scrollView.contentOffset.y
            let delta = y - lastScrollOffsetY
            lastScrollOffsetY = y
            if y < 40 {
                if parent.store.isBarCollapsed { withAnimation(Motion.snappy()) { parent.store.isBarCollapsed = false } }
                return
            }
            if delta > 14, !parent.store.isBarCollapsed {
                withAnimation(Motion.snappy()) { parent.store.isBarCollapsed = true }
            } else if delta < -10, parent.store.isBarCollapsed {
                withAnimation(Motion.snappy()) { parent.store.isBarCollapsed = false }
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "darkOnionStats", let dict = message.body as? [String: Any] else { return }
            Task { @MainActor in
                if let b = dict["blocked"] as? Int { self.parent.settings.totalBlockedTrackers += b }
                if let r = dict["redirect"] as? Int { self.parent.settings.totalBlockedRedirects += r }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
            let scheme = url.scheme?.lowercased() ?? ""
            if ["http", "https", "about", "blob", "data", "file"].contains(scheme) {
                // Block known ad/popunder navigation redirects
                if parent.settings.effectiveAdBlockMode(for: webView.url?.host) == .premium,
                   let host = url.host?.lowercased(),
                   ContentBlockerService.premiumAdAndAdultPopupDomains.contains(where: { host.hasSuffix($0) }) {
                    Task { @MainActor in
                        self.parent.settings.totalBlockedRedirects += 1
                    }
                    decisionHandler(.cancel)
                    return
                }
                decisionHandler(.allow)
                return
            }
            if parent.settings.confirmExternalApps {
                Task { @MainActor in self.parent.store.pendingExternalURL = url }
            } else {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if let http = navigationResponse.response as? HTTPURLResponse,
               let disp = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased(),
               disp.contains("attachment") { decisionHandler(.download); return }
            decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                self.parent.store.updateActiveTabMeta(url: webView.url, title: webView.title)
                let darkOn = self.parent.settings.preference(for: webView.url?.host).forceDarkCSS ?? self.parent.settings.forceDarkWebsites
                if darkOn { self.applyDarkCSS(on: webView, enabled: true) }
                // Restore comic scroll position softly
                if let saved = self.parent.store.activeTab?.scrollProgress, saved > 0.02 {
                    let js = "setTimeout(function(){ window.scrollTo(0, document.body.scrollHeight * \(saved)); }, 250);"
                    webView.evaluateJavaScript(js, completionHandler: nil)
                }
                if let tabID = self.currentTabID, !(self.parent.tab.scope == .vault && self.parent.settings.vaultBlurPreviews) {
                    let snapCfg = WKSnapshotConfiguration(); snapCfg.snapshotWidth = 260
                    webView.takeSnapshot(with: snapCfg) { img, _ in
                        if let img { Task { @MainActor in self.parent.store.tabSnapshots[tabID] = img } }
                    }
                }
            }
        }

        // Strict Anti-Redirect on popup windows (stops new ad tabs when turning comic pages!)
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            guard navigationAction.targetFrame == nil, let url = navigationAction.request.url else { return nil }
            let pref = parent.settings.preference(for: webView.url?.host)
            if parent.settings.antiRedirectEnabled && pref.antiRedirectEnabled,
               let sourceHost = webView.url?.host?.lowercased(),
               let destHost = url.host?.lowercased(),
               destHost != sourceHost && !destHost.hasSuffix("." + sourceHost) && !sourceHost.hasSuffix("." + destHost) {
                Task { @MainActor in
                    self.parent.settings.totalBlockedRedirects += 1
                    self.parent.store.showToast(L10n.t("Заблокирован рекламный редирект", "Ad redirect blocked"), symbol: "hand.raised.fill", style: .info)
                }
                return nil
            }
            Task { @MainActor in self.parent.store.newTab(scope: self.parent.tab.scope, url: url, makeActive: true) }
            return nil
        }

        func webView(_ webView: WKWebView, contextMenuConfigurationForElement elementInfo: WKContextMenuElementInfo, completionHandler: @escaping (UIContextMenuConfiguration?) -> Void) {
            guard let linkURL = elementInfo.linkURL else { completionHandler(nil); return }
            let isImage = ["jpg", "jpeg", "png", "webp", "gif", "avif"].contains(linkURL.pathExtension.lowercased())
            let cfg = UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
                var items: [UIMenuElement] = [
                    UIAction(title: "В новой вкладке", image: UIImage(systemName: "plus.square.on.square")) { _ in
                        Task { @MainActor in self.parent.store.newTab(scope: self.parent.tab.scope, url: linkURL, makeActive: false) }
                    },
                    UIAction(title: "В папку «\(self.parent.settings.effectiveVaultName)»", image: UIImage(systemName: "lock.fill")) { _ in
                        Task { @MainActor in self.parent.store.moveTabToVault(linkURL) }
                    },
                    UIAction(title: "Скопировать ссылку", image: UIImage(systemName: "doc.on.doc")) { _ in
                        UIPasteboard.general.string = linkURL.absoluteString
                        Task { @MainActor in Haptics.light() }
                    }
                ]
                if isImage {
                    items.append(UIAction(title: "Сохранить фото оффлайн", image: UIImage(systemName: "photo.badge.arrow.down")) { _ in
                        Task {
                            if let data = await ImageOCRService.downloadImageData(from: linkURL, usingTor: self.parent.tor.phase.isConnected) {
                                await MainActor.run {
                                    OfflineArchiveManager.shared.saveImage(data: data, title: linkURL.lastPathComponent, sourceURL: linkURL.absoluteString, ext: linkURL.pathExtension.isEmpty ? "jpg" : linkURL.pathExtension)
                                    self.parent.store.showToast("Фото сохранено оффлайн", symbol: "photo.fill", style: .success)
                                }
                            }
                        }
                    })
                    items.append(UIAction(title: "Перевести текст на фото", image: UIImage(systemName: "text.viewfinder")) { _ in
                        Task {
                            if let data = await ImageOCRService.downloadImageData(from: linkURL, usingTor: self.parent.tor.phase.isConnected),
                               let image = UIImage(data: data) {
                                let text = await ImageOCRService.recognizeText(from: image)
                                await MainActor.run {
                                    self.parent.store.ocrExtractedText = text.isEmpty ? "Текст на изображении не найден." : text
                                    self.parent.store.showOCRTranslator = true
                                }
                            }
                        }
                    })
                }
                return UIMenu(title: linkURL.host ?? "Ссылка", children: items)
            }
            completionHandler(cfg)
        }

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
            let size = (try? FileManager.default.attributesOfItem(atPath: DownloadsManager.shared.fileURL(for: item).path)[.size] as? Int64) ?? 0
            DownloadsManager.shared.markDone(id: id, size: size)
            Task { @MainActor in self.parent.store.showToast("Загружено: \(item.filename)", symbol: "arrow.down.circle.fill", style: .success) }
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            guard let id = activeDownloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
            DownloadsManager.shared.markFailed(id: id, message: error.localizedDescription)
        }

        deinit {
            progressObs?.invalidate(); titleObs?.invalidate(); backObs?.invalidate(); forwardObs?.invalidate(); loadingObs?.invalidate()
        }
    }
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(_ delegate: WKScriptMessageHandler) { self.delegate = delegate }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}
