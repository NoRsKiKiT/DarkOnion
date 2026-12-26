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
        webView.scrollView.refreshControl?.isEnabled = settings.pullToRefreshEnabled
        if store.boundWebViewID != ObjectIdentifier(webView) {
            context.coordinator.attachHandlers(to: webView)
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.invalidateObservers()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "darkOnionStats")
        webView.scrollView.delegate = nil
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        if coordinator.parent.store.boundWebViewID == ObjectIdentifier(webView) {
            coordinator.parent.store.boundWebViewID = nil
            coordinator.parent.store.passwordFieldFocused = false
        }
    }

    private func buildWebView(coordinator: Coordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = settings.blockAutoplay ? .all : []
        config.allowsPictureInPictureMediaPlayback = true

        let dataStore: WKWebsiteDataStore
        if let proxyCfg = tor.activeProxyConfiguration {
            // Never mutate WKWebsiteDataStore.default().proxyConfigurations:
            // WebKit ignores updated proxies on pooled clearnet connections.
            dataStore = WKWebsiteDataStore.nonPersistent()
            dataStore.proxyConfigurations = [proxyCfg]
        } else {
            switch tab.scope {
            case .incognito: dataStore = WKWebsiteDataStore.nonPersistent()
            case .vault:
                dataStore = settings.vaultPersistCookies
                    ? WKWebsiteDataStore(forIdentifier: store.vaultDataStoreUUID)
                    : WKWebsiteDataStore.nonPersistent()
            case .regular: dataStore = WKWebsiteDataStore.default()
            }
        }
        config.websiteDataStore = dataStore

        let pref = settings.preference(for: url.host)
        let desktop = pref.desktopMode ?? tab.desktopMode
        let allowJS = (settings.securityLevel != .paranoid) && pref.allowJavaScript
        let effectiveAdBlock = pref.adBlockOverride ?? settings.adBlockMode
        let effectiveCookie = pref.cookieModeOverride ?? settings.cookieBannerMode
        let effectiveAutoplayBlock = pref.blockAutoplay ?? settings.blockAutoplay
        let effectiveZoom = pref.pageZoom ?? settings.defaultPageZoom
        config.mediaTypesRequiringUserActionForPlayback = effectiveAutoplayBlock ? .all : []

        let pagePrefs = WKWebpagePreferences()
        pagePrefs.allowsContentJavaScript = allowJS
        pagePrefs.preferredContentMode = desktop ? .desktop : .mobile
        config.defaultWebpagePreferences = pagePrefs
        config.preferences.javaScriptCanOpenWindowsAutomatically = !settings.blockPopups && effectiveAdBlock != .premium

        let ucc = WKUserContentController()
        ucc.add(WeakScriptMessageHandler(coordinator), name: "darkOnionStats")
        ucc.addUserScript(WKUserScript(source: ContentBlockerService.trackerCounterScriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        ucc.addUserScript(WKUserScript(source: ContentBlockerService.imageContextScriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        if settings.blockWebRTC {
            ucc.addUserScript(WKUserScript(source: ContentBlockerService.blockWebRTCScriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        if settings.antiRedirectEnabled && pref.antiRedirectEnabled {
            ucc.addUserScript(WKUserScript(source: ContentBlockerService.antiRedirectScriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        if effectiveCookie != .off {
            ucc.addUserScript(WKUserScript(source: ContentBlockerService.cookieBannerScriptSource(mode: effectiveCookie), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        if settings.videoHUDEnabled {
            ucc.addUserScript(WKUserScript(source: ContentBlockerService.videoEnhancerScriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        if settings.offerSavePasswords && tab.scope != .incognito {
            ucc.addUserScript(WKUserScript(source: ContentBlockerService.passwordFormScriptSource, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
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
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #else
        if #available(iOS 16.4, *) { webView.isInspectable = false }
        #endif
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator
        webView.allowsBackForwardNavigationGestures = settings.edgeSwipeNavigation
        webView.allowsLinkPreview = settings.linkPreviewsEnabled
        webView.pageZoom = CGFloat(max(0.85, min(1.50, effectiveZoom)))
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

        let imgPress = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleImageLongPress(_:)))
        imgPress.minimumPressDuration = 0.17
        imgPress.delegate = coordinator
        webView.addGestureRecognizer(imgPress)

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

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var parent: WebViewContainer
        var currentTabID: UUID?
        var lastDesktopState = false
        private var progressObs: NSKeyValueObservation?
        private var titleObs: NSKeyValueObservation?
        private var backObs: NSKeyValueObservation?
        private var forwardObs: NSKeyValueObservation?
        private var loadingObs: NSKeyValueObservation?
        private var lastScrollOffsetY: CGFloat = 0
        private var activeDownloads: [ObjectIdentifier: UUID] = [:]
        private var lastTouchedImageURL: URL?
        private var lastTouchedImageAt: Date = .distantPast
        private var lastContextMenuAt: Date = .distantPast
        private var lastEmittedProgress: Double = -1
        private var comicScrollObserver: NSObjectProtocol?

        init(_ parent: WebViewContainer) { self.parent = parent }

        func invalidateObservers() {
            progressObs?.invalidate(); progressObs = nil
            loadingObs?.invalidate(); loadingObs = nil
            backObs?.invalidate(); backObs = nil
            forwardObs?.invalidate(); forwardObs = nil
            titleObs?.invalidate(); titleObs = nil
            if let obs = comicScrollObserver {
                NotificationCenter.default.removeObserver(obs)
                comicScrollObserver = nil
            }
        }

        func observe(_ webView: WKWebView) {
            progressObs = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                let p = wv.estimatedProgress
                guard let self else { return }
                if abs(p - self.lastEmittedProgress) >= 0.02 || p == 0 || p >= 1.0 {
                    self.lastEmittedProgress = p
                    DispatchQueue.main.async { [weak self] in
                        self?.parent.store.loadProgress = p
                    }
                }
            }
            loadingObs = webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
                let loading = wv.isLoading
                DispatchQueue.main.async { [weak self] in
                    self?.parent.store.isLoading = loading
                }
            }
            backObs = webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                let can = wv.canGoBack
                DispatchQueue.main.async { [weak self] in
                    self?.parent.store.canGoBack = can
                }
            }
            forwardObs = webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
                let can = wv.canGoForward
                DispatchQueue.main.async { [weak self] in
                    self?.parent.store.canGoForward = can
                }
            }
            titleObs = webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
                let u = wv.url
                let t = wv.title
                DispatchQueue.main.async { [weak self] in
                    guard let self, let tabID = self.currentTabID else { return }
                    self.parent.store.updateTabMeta(tabID: tabID, url: u, title: t)
                }
            }
            if let old = comicScrollObserver {
                NotificationCenter.default.removeObserver(old)
            }
            comicScrollObserver = NotificationCenter.default.addObserver(forName: .darkOnionComicScroll, object: nil, queue: .main) { [weak webView] note in
                guard let webView, let dir = note.object as? Int else { return }
                let sv = webView.scrollView
                let step = sv.bounds.height * 0.86
                let minY = -sv.adjustedContentInset.top
                let maxY = max(minY, sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom)
                let targetY = max(minY, min(maxY, sv.contentOffset.y + CGFloat(dir) * step))
                sv.setContentOffset(CGPoint(x: sv.contentOffset.x, y: targetY), animated: true)
            }
        }

        func attachHandlers(to webView: WKWebView) {
            let store = parent.store
            store.boundWebViewID = ObjectIdentifier(webView)
            store.reloadCommand = { [weak webView] in webView?.reload() }
            store.stopCommand = { [weak webView] in webView?.stopLoading() }
            store.goBackCommand = { [weak webView] in webView?.goBack() }
            store.goForwardCommand = { [weak webView] in webView?.goForward() }
            store.navigateCommand = { [weak webView] url in webView?.load(URLRequest(url: url)) }
            store.applyPageZoomCommand = { [weak webView] zoom in
                webView?.pageZoom = CGFloat(max(0.85, min(1.50, zoom)))
            }
            store.listAllVideosCommand = { [weak webView] in
                webView?.evaluateJavaScript("window.__darkOnionListAllVideos && window.__darkOnionListAllVideos();", completionHandler: nil)
            }
            store.clearCacheCommand = { [weak webView] in
                guard let webView else { return }
                let types: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache, WKWebsiteDataTypeOfflineWebApplicationCache]
                webView.configuration.websiteDataStore.removeData(ofTypes: types, modifiedSince: .distantPast) {}
            }
            store.clearSiteDataCommand = { [weak webView] rawHost in
                guard let webView else { return }
                let targetHost = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    .replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
                guard !targetHost.isEmpty else { return }
                let ds = webView.configuration.websiteDataStore
                let types = WKWebsiteDataStore.allWebsiteDataTypes()
                ds.fetchDataRecords(ofTypes: types) { records in
                    let matched = records.filter { r in
                        let name = r.displayName.lowercased()
                        return name == targetHost || name.hasSuffix("." + targetHost) || targetHost.hasSuffix("." + name)
                    }
                    if !matched.isEmpty {
                        ds.removeData(ofTypes: types, for: matched) {}
                    }
                }
            }
            store.videoSeekCommand = { [weak webView] delta in webView?.evaluateJavaScript("window.__darkOnionSeek && window.__darkOnionSeek(\(delta));", completionHandler: nil) }
            store.videoSpeedCommand = { [weak webView] rate in webView?.evaluateJavaScript("window.__darkOnionSetSpeed && window.__darkOnionSetSpeed(\(rate));", completionHandler: nil) }
            store.videoPiPCommand = { [weak webView] in webView?.evaluateJavaScript("window.__darkOnionTogglePiP && window.__darkOnionTogglePiP();", completionHandler: nil) }
            store.mediaPlayCommand = { [weak webView] in webView?.evaluateJavaScript("window.__darkOnionMediaPlay && window.__darkOnionMediaPlay();", completionHandler: nil) }
            store.mediaPauseCommand = { [weak webView] in webView?.evaluateJavaScript("window.__darkOnionMediaPause && window.__darkOnionMediaPause();", completionHandler: nil) }
            store.mediaTogglePlayCommand = { [weak webView] in webView?.evaluateJavaScript("window.__darkOnionMediaToggle && window.__darkOnionMediaToggle();", completionHandler: nil) }
            store.mediaSeekToCommand = { [weak webView] sec in webView?.evaluateJavaScript("window.__darkOnionMediaSeekTo && window.__darkOnionMediaSeekTo(\(sec));", completionHandler: nil) }
            store.autoEnterPiPIfPlayingCommand = { [weak webView] in
                webView?.evaluateJavaScript("window.__darkOnionEnterPiPIfPlaying && window.__darkOnionEnterPiPIfPlaying();", completionHandler: nil)
            }
            store.translatePageCommand = { [weak webView] lang in
                guard let webView else { return }
                webView.evaluateJavaScript(ContentBlockerService.livePageTranslateScriptSource(target: lang), completionHandler: nil)
            }
            store.fillLoginCommand = { [weak webView] user, pass in
                guard let webView,
                      let data = try? JSONSerialization.data(withJSONObject: [user, pass], options: []),
                      let json = String(data: data, encoding: .utf8) else { return }
                let js = "var a=\(json); window.__darkOnionFillLogin && window.__darkOnionFillLogin(a[0], a[1]);"
                webView.evaluateJavaScript(js, completionHandler: nil)
            }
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
            store.fetchCookiesForURLCommand = { [weak webView] targetURL, callback in
                guard let webView else { callback(nil, nil, nil); return }
                let referer = webView.url?.absoluteString
                let ua = webView.customUserAgent
                webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                    let host = targetURL.host?.lowercased() ?? ""
                    let matched = cookies.filter { c in
                        let dom = c.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                        return !dom.isEmpty && (host == dom || host.hasSuffix("." + dom))
                    }
                    let header = matched.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                    Task { @MainActor in
                        callback(header.isEmpty ? nil : header, referer, ua)
                    }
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
            store.rescanVideosCommand = { [weak webView] in
                webView?.evaluateJavaScript("window.__darkOnionScanVideos && window.__darkOnionScanVideos();", completionHandler: nil)
            }
            store.pickActiveVideoCommand = { [weak webView, weak store] in
                guard let webView else {
                    store?.showVideoDownloader = true
                    return
                }
                webView.evaluateJavaScript("window.__darkOnionPickActiveVideo && window.__darkOnionPickActiveVideo();") { _, err in
                    if err != nil {
                        Task { @MainActor in store?.showVideoDownloader = true }
                    }
                }
            }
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

        @objc func handlePullToRefresh(_ sender: UIRefreshControl) {
            Task { @MainActor in Haptics.light() }
            parent.store.reloadCommand?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { sender.endRefreshing() }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }

        @objc func handleImageLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let webView = gesture.view as? WKWebView else { return }
            let pt = gesture.location(in: webView)
            let js = "window.__darkOnionImageAt ? window.__darkOnionImageAt(\(Int(pt.x)), \(Int(pt.y))) : null;"
            webView.evaluateJavaScript(js) { [weak self, weak webView] raw, _ in
                guard let self, let webView else { return }
                guard let str = raw as? String, !str.isEmpty, let imgURL = URL(string: str),
                      ["http", "https"].contains(imgURL.scheme?.lowercased() ?? "") else {
                    self.lastTouchedImageURL = nil
                    return
                }
                // Minimal dedupe window so native link menu still wins without perceptible delay
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
                    guard Date().timeIntervalSince(self.lastContextMenuAt) > 0.6 else { return }
                    self.presentImageActionSheet(for: imgURL, in: webView, at: pt)
                }
            }
        }

        private func presentImageActionSheet(for imageURL: URL, in webView: WKWebView, at point: CGPoint) {
            guard let root = webView.window?.rootViewController else { return }
            var top = root
            while let presented = top.presentedViewController { top = presented }
            guard !(top is UIAlertController) else { return }
            Task { @MainActor in Haptics.medium() }

            let sheet = UIAlertController(title: imageURL.host, message: L10n.t("Изображение в оригинальном качестве", "Original quality image"), preferredStyle: .actionSheet)
            sheet.addAction(UIAlertAction(title: L10n.t("Сохранить в галерею", "Save to Photos"), style: .default) { [weak self, weak webView] _ in
                guard let self, let webView else { return }
                self.saveImageToGallery(imageURL, from: webView)
            })
            sheet.addAction(UIAlertAction(title: L10n.t("Сохранить в Файлы", "Save to Files"), style: .default) { [weak self, weak webView] _ in
                guard let self, let webView else { return }
                self.saveImageToFiles(imageURL, from: webView)
            })
            sheet.addAction(UIAlertAction(title: L10n.t("Открыть в новой вкладке", "Open in New Tab"), style: .default) { [weak self] _ in
                guard let self else { return }
                Task { @MainActor in self.parent.store.newTab(scope: self.parent.tab.scope, url: imageURL, makeActive: false) }
            })
            sheet.addAction(UIAlertAction(title: L10n.t("Скопировать ссылку", "Copy Link"), style: .default) { _ in
                UIPasteboard.general.string = imageURL.absoluteString
                Task { @MainActor in Haptics.light() }
            })
            sheet.addAction(UIAlertAction(title: L10n.t("Отмена", "Cancel"), style: .cancel))
            if let pop = sheet.popoverPresentationController {
                pop.sourceView = webView
                pop.sourceRect = CGRect(x: point.x, y: point.y, width: 1, height: 1)
            }
            top.present(sheet, animated: true)
        }

        private func fetchRequestHeaders(for targetURL: URL, from webView: WKWebView, completion: @escaping @MainActor (String?, String?, String?) -> Void) {
            let referer = webView.url?.absoluteString
            let ua = webView.customUserAgent
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                let host = targetURL.host?.lowercased() ?? ""
                let matched = cookies.filter { c in
                    let dom = c.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                    return !dom.isEmpty && (host == dom || host.hasSuffix("." + dom))
                }
                let header = matched.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                Task { @MainActor in
                    completion(header.isEmpty ? nil : header, referer, ua)
                }
            }
        }

        private func saveImageToGallery(_ imageURL: URL, from webView: WKWebView) {
            fetchRequestHeaders(for: imageURL, from: webView) { [weak self] cookie, referer, ua in
                guard let self else { return }
                let useTor = self.parent.tor.phase.isConnected
                Task {
                    if let (data, ext) = await ImageSaveService.downloadOriginalImageData(from: imageURL, usingTor: useTor, referer: referer, cookieHeader: cookie, userAgent: ua) {
                        let baseName = imageURL.deletingPathExtension().lastPathComponent
                        let safeBase = baseName.isEmpty ? "darkonion-photo" : baseName
                        let filename = "\(safeBase).\(ext)"
                        await MainActor.run {
                            ImageSaveService.saveOriginalImageToPhotos(data: data, filename: filename) { ok, msg in
                                self.parent.store.showToast(msg, symbol: ok ? "photo.fill" : "exclamationmark.triangle.fill", style: ok ? .success : .warning)
                            }
                        }
                    } else {
                        await MainActor.run {
                            self.parent.store.showToast(L10n.t("Не удалось скачать фото", "Failed to download photo"), symbol: "exclamationmark.triangle.fill", style: .warning)
                        }
                    }
                }
            }
        }

        private func saveImageToFiles(_ imageURL: URL, from webView: WKWebView) {
            fetchRequestHeaders(for: imageURL, from: webView) { [weak self] cookie, referer, ua in
                guard let self else { return }
                let useTor = self.parent.tor.phase.isConnected
                Task {
                    if let (data, ext) = await ImageSaveService.downloadOriginalImageData(from: imageURL, usingTor: useTor, referer: referer, cookieHeader: cookie, userAgent: ua) {
                        let baseName = imageURL.deletingPathExtension().lastPathComponent
                        let safeBase = baseName.isEmpty ? "darkonion-photo" : baseName
                        let filename = "\(safeBase).\(ext)"
                        await MainActor.run {
                            let ok = DownloadsManager.shared.saveImageData(data, suggestedName: filename, sourceURL: imageURL.absoluteString)
                            self.parent.store.showToast(
                                ok ? L10n.t("Сохранено в Файлы (оригинал)", "Saved to Files (original)") : L10n.t("Не удалось сохранить", "Failed to save"),
                                symbol: ok ? "folder.fill" : "exclamationmark.triangle.fill",
                                style: ok ? .success : .warning
                            )
                        }
                    } else {
                        await MainActor.run {
                            self.parent.store.showToast(L10n.t("Не удалось скачать фото", "Failed to download photo"), symbol: "exclamationmark.triangle.fill", style: .warning)
                        }
                    }
                }
            }
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            if !parent.store.isEditingAddress,
               let tabID = currentTabID,
               tabID == parent.store.activeTabID {
                let inset = scrollView.adjustedContentInset
                let scrollable = scrollView.contentSize.height - scrollView.bounds.height + inset.top + inset.bottom
                if scrollable > 40 {
                    let progress = Double((scrollView.contentOffset.y + inset.top) / scrollable)
                    parent.store.updateActiveTabScrollProgress(progress)
                }
            }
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
            let isMainFrame = message.frameInfo.isMainFrame
            let currentHost = message.webView?.url?.host?.lowercased()
            Task { @MainActor in
                if let b = dict["blocked"] as? Int {
                    self.parent.settings.totalBlockedTrackers += b
                    self.parent.settings.recordBlockedEvent(b)
                }
                if let r = dict["redirect"] as? Int {
                    self.parent.settings.totalBlockedRedirects += r
                    self.parent.settings.recordBlockedEvent(r)
                }
                if let mp = dict["mediaPlaybackState"] as? [String: Any] {
                    MediaNowPlayingService.shared.update(
                        title: (mp["title"] as? String) ?? "",
                        host: (mp["host"] as? String) ?? "",
                        duration: (mp["duration"] as? Double) ?? 0,
                        currentTime: (mp["currentTime"] as? Double) ?? 0,
                        isPlaying: (mp["playing"] as? Bool) ?? false
                    )
                }
                if (dict["openVideoDownloader"] as? Bool) == true {
                    self.parent.store.cancelVideoHUDAutoHide()
                    self.parent.store.applySelectedVideo(dict: dict["selectedVideo"] as? [String: Any])
                    self.parent.store.showVideoDownloader = true
                }
                if let rawAll = dict["allVideoStreams"] as? [[String: Any]] {
                    var list: [DetectedVideoItem] = []
                    for entry in rawAll {
                        guard let u = entry["url"] as? String, !u.isEmpty else { continue }
                        let lower = u.lowercased()
                        let fmt: VideoStreamFormat = lower.contains(".m3u8") ? .hls : (lower.contains(".webm") ? .webm : (lower.contains(".mov") ? .mov : (lower.contains(".m4v") ? .m4v : .mp4)))
                        let title = ((entry["title"] as? String) ?? "Video").trimmingCharacters(in: .whitespacesAndNewlines)
                        let host = ((entry["host"] as? String) ?? "").replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
                        let hint = (entry["hint"] as? String) ?? ""
                        list.append(DetectedVideoItem(id: u, urlString: u, title: title.isEmpty ? "Video" : title, format: fmt, qualityHint: hint, pageHost: host))
                    }
                    self.parent.store.fallbackVideoStreams = list
                    if list.isEmpty {
                        self.parent.store.showToast(L10n.t("Потоки не найдены — попробуйте запустить видео", "No streams found — play the video first"), symbol: "film", style: .info)
                    }
                }
                if let imgStr = dict["touchedImage"] as? String {
                    if imgStr.isEmpty {
                        self.lastTouchedImageURL = nil
                        self.lastTouchedImageAt = .distantPast
                    } else if let imgURL = URL(string: imgStr) {
                        self.lastTouchedImageURL = imgURL
                        self.lastTouchedImageAt = Date()
                    }
                }
                if let v = dict["detectedVideo"] as? [String: Any], let vURL = v["url"] as? String {
                    self.parent.store.registerDetectedVideo(
                        urlString: vURL,
                        title: (v["title"] as? String) ?? "Video",
                        host: (v["host"] as? String) ?? "",
                        hint: (v["hint"] as? String) ?? ""
                    )
                }
                if isMainFrame && self.parent.settings.offerSavePasswords && self.parent.tab.scope != .incognito {
                    if let focused = dict["passwordFieldFocused"] as? Bool {
                        if self.parent.store.passwordFieldFocused != focused {
                            withAnimation(Motion.snappy(reduced: self.parent.settings.reducedMotionOverride)) {
                                self.parent.store.passwordFieldFocused = focused
                            }
                        }
                    }
                    if let pwd = dict["passwordSubmitted"] as? [String: Any],
                       let host = pwd["host"] as? String,
                       let pass = pwd["password"] as? String,
                       let currentHost, !currentHost.isEmpty,
                       host.lowercased() == currentHost {
                        let user = (pwd["username"] as? String) ?? ""
                        withAnimation(Motion.snappy(reduced: self.parent.settings.reducedMotionOverride)) {
                            PasswordManagerService.shared.offerToSave(domain: currentHost, username: user, password: pass)
                        }
                    }
                }
                if let state = dict["pageTranslateState"] as? Bool {
                    self.parent.store.isPageTranslated = state
                }
                if let batch = dict["translatePageBatch"] as? [String: Any],
                   let batchId = batch["id"] as? Int,
                   let texts = batch["texts"] as? [String],
                   let target = batch["target"] as? String,
                   let wv = message.webView {
                    let isOnionPage = (wv.url?.host?.lowercased().hasSuffix(".onion") == true)
                    let useTor = isOnionPage && self.parent.tor.phase.isConnected
                    Task {
                        let translated = await LiveTranslationService.shared.translateBatch(texts, target: target, useTor: useTor)
                        guard let jsonData = try? JSONSerialization.data(withJSONObject: translated, options: []),
                              let jsonStr = String(data: jsonData, encoding: .utf8) else { return }
                        await MainActor.run {
                            wv.evaluateJavaScript("window.__doApplyTextBatch && window.__doApplyTextBatch(\(batchId), \(jsonStr));", completionHandler: nil)
                        }
                    }
                }
                if let imgReq = dict["translateImageURL"] as? [String: Any],
                   let urlStr = imgReq["url"] as? String,
                   let imgURL = URL(string: urlStr),
                   let target = imgReq["target"] as? String,
                   let wv = message.webView {
                    let inlineDataURL = (imgReq["dataURL"] as? String) ?? ""
                    let isOnionPage = (wv.url?.host?.lowercased().hasSuffix(".onion") == true)
                    let useTor = isOnionPage && self.parent.tor.phase.isConnected

                    let cacheKey = "\(target)|\(urlStr)"
                    let sendOverlay: ([OCRTextBlock]) -> Void = { [weak wv] blocks in
                        guard !blocks.isEmpty else { return }
                        var payload: [[String: Any]] = []
                        for b in blocks {
                            let t = (b.translatedText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !t.isEmpty else { continue }
                            let bb = b.boundingBox
                            payload.append([
                                "x": Double(bb.minX),
                                "y": Double(1.0 - bb.maxY),
                                "w": Double(bb.width),
                                "h": Double(bb.height),
                                "t": t,
                                "bg": b.bgHex,
                                "fg": b.fgHex
                            ])
                        }
                        guard !payload.isEmpty,
                              let urlData = try? JSONSerialization.data(withJSONObject: [urlStr], options: []),
                              let urlJson = String(data: urlData, encoding: .utf8),
                              let pData = try? JSONSerialization.data(withJSONObject: payload, options: []),
                              let pJson = String(data: pData, encoding: .utf8) else { return }
                        Task { @MainActor in
                            wv?.evaluateJavaScript("window.__doApplyImageOverlay && window.__doApplyImageOverlay(\(urlJson)[0], \(pJson));", completionHandler: nil)
                        }
                    }

                    if let cached = ImageOCRService.cachedBlocks(forKey: cacheKey) {
                        sendOverlay(cached)
                        return
                    }

                    let processImage: (UIImage) -> Void = { [weak wv] image in
                        guard wv != nil else { return }
                        Task {
                            var blocks = await ImageOCRService.recognizeBlocks(from: image)
                            guard !blocks.isEmpty else { return }
                            let translated = await LiveTranslationService.shared.translateBatch(blocks.map(\.text), target: target, useTor: useTor)
                            for i in 0..<min(blocks.count, translated.count) {
                                blocks[i].translatedText = translated[i]
                            }
                            ImageOCRService.storeCachedBlocks(blocks, forKey: cacheKey)
                            sendOverlay(blocks)
                        }
                    }

                    if let commaIdx = inlineDataURL.firstIndex(of: ","),
                       inlineDataURL.hasPrefix("data:image/"),
                       let rawData = Data(base64Encoded: String(inlineDataURL[inlineDataURL.index(after: commaIdx)...])),
                       let image = UIImage(data: rawData) {
                        processImage(image)
                    } else {
                        self.fetchRequestHeaders(for: imgURL, from: wv) { [weak wv] cookie, referer, ua in
                            guard wv != nil else { return }
                            Task {
                                guard let data = await ImageOCRService.downloadImageData(from: imgURL, usingTor: useTor, referer: referer, cookieHeader: cookie, userAgent: ua),
                                      let image = UIImage(data: data) else { return }
                                processImage(image)
                            }
                        }
                    }
                }
            }
        }

        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            let pref = parent.settings.preference(for: origin.host)
            let policy: SitePermissionPolicy
            switch type {
            case .camera:
                policy = pref.cameraPermission
            case .microphone:
                policy = pref.microphonePermission
            case .cameraAndMicrophone:
                if pref.cameraPermission == .deny || pref.microphonePermission == .deny {
                    policy = .deny
                } else if pref.cameraPermission == .allow && pref.microphonePermission == .allow {
                    policy = .allow
                } else {
                    policy = .ask
                }
            @unknown default:
                policy = .ask
            }
            switch policy {
            case .allow: decisionHandler(.grant)
            case .deny: decisionHandler(.deny)
            case .ask: decisionHandler(.prompt)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
            let scheme = url.scheme?.lowercased() ?? ""
            // Hard block dangerous script schemes
            if ["javascript", "vbscript"].contains(scheme) {
                decisionHandler(.cancel)
                return
            }
            // Restrict file: URLs strictly to app's OfflineArchive and Downloads directories
            if scheme == "file" {
                let path = url.standardizedFileURL.path
                let allowedArchive = OfflineArchiveManager.shared.directory.standardizedFileURL.path
                let allowedDownloads = DownloadsManager.shared.downloadsDirectory.standardizedFileURL.path
                decisionHandler((path.hasPrefix(allowedArchive) || path.hasPrefix(allowedDownloads)) ? .allow : .cancel)
                return
            }
            if ["http", "https", "about", "blob", "data"].contains(scheme) {
                // Defense-in-depth fail-closed Kill-Switch enforcement
                if (scheme == "http" || scheme == "https"), parent.tor.shouldBlockClearnetRequests {
                    decisionHandler(.cancel)
                    return
                }
                // Optional HTTPS-Only upgrade for clearnet main-frame navigations (never breaks http://*.onion!)
                if parent.settings.httpsOnlyClearnet,
                   scheme == "http",
                   navigationAction.targetFrame?.isMainFrame == true,
                   let host = url.host?.lowercased(),
                   !host.hasSuffix(".onion"),
                   host != "localhost",
                   host != "127.0.0.1",
                   var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                    comps.scheme = "https"
                    if let upgraded = comps.url {
                        decisionHandler(.cancel)
                        webView.load(URLRequest(url: upgraded))
                        return
                    }
                }
                // Block known ad/popunder navigation redirects
                if parent.settings.effectiveAdBlockMode(for: webView.url?.host) == .premium,
                   let host = url.host?.lowercased(),
                   ContentBlockerService.premiumAdAndAdultPopupDomains.contains(where: { host.hasSuffix($0) }) {
                    Task { @MainActor in
                        self.parent.settings.totalBlockedRedirects += 1
                        self.parent.settings.recordBlockedEvent(1)
                    }
                    decisionHandler(.cancel)
                    return
                }
                decisionHandler(.allow)
                return
            }
            let pref = parent.settings.preference(for: webView.url?.host)
            switch pref.externalAppsPolicy {
            case .deny:
                decisionHandler(.cancel)
            case .allow:
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
            case .ask:
                if parent.settings.confirmExternalApps {
                    Task { @MainActor in self.parent.store.pendingExternalURL = url }
                } else {
                    UIApplication.shared.open(url)
                }
                decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            let pref = parent.settings.preference(for: webView.url?.host)
            if let http = navigationResponse.response as? HTTPURLResponse,
               let disp = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased(),
               disp.contains("attachment") {
                decisionHandler(pref.downloadsPolicy == .deny ? .cancel : .download)
                return
            }
            if navigationResponse.canShowMIMEType {
                decisionHandler(.allow)
            } else {
                decisionHandler(pref.downloadsPolicy == .deny ? .cancel : .download)
            }
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                self.parent.store.isPageTranslated = false
                if let tabID = self.currentTabID {
                    self.parent.store.updateTabMeta(tabID: tabID, url: webView.url, title: webView.title)
                }
                let pref = self.parent.settings.preference(for: webView.url?.host)
                if pref.autoTranslateRU {
                    let lang = self.parent.settings.translationTarget.rawValue
                    webView.evaluateJavaScript(ContentBlockerService.livePageTranslateScriptSource(target: lang), completionHandler: nil)
                } else if pref.autoReaderMode {
                    self.parent.store.extractReaderCommand? { title, blocks in
                        Task { @MainActor in
                            guard blocks.count >= 2 else { return }
                            self.parent.store.readerTitle = title
                            self.parent.store.readerBlocks = blocks
                            self.parent.store.showReaderMode = true
                        }
                    }
                }
                // Restore comic / Read Later scroll position softly for this tab
                if let tabID = self.currentTabID,
                   let tab = self.parent.store.tabs.first(where: { $0.id == tabID }),
                   tab.scrollProgress.isFinite,
                   tab.scrollProgress > 0.02 {
                    let clamped = max(0.0, min(1.0, tab.scrollProgress))
                    let js = "setTimeout(function(){ var maxY = Math.max(0, document.documentElement.scrollHeight - window.innerHeight); window.scrollTo(0, maxY * \(clamped)); }, 250);"
                    webView.evaluateJavaScript(js, completionHandler: nil)
                }
                if let tabID = self.currentTabID, !(self.parent.tab.scope == .vault && self.parent.settings.vaultBlurPreviews) {
                    let snapCfg = WKSnapshotConfiguration(); snapCfg.snapshotWidth = 320
                    webView.takeSnapshot(with: snapCfg) { img, _ in
                        if let img { Task { @MainActor in self.parent.store.tabSnapshots[tabID] = img } }
                    }
                }
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            renderErrorPage(in: webView, error: error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            renderErrorPage(in: webView, error: error)
        }

        private func renderErrorPage(in webView: WKWebView, error: Error) {
            let nsErr = error as NSError
            if nsErr.code == NSURLErrorCancelled { return }
            if nsErr.domain == "WebKitErrorDomain" && (nsErr.code == 102 || nsErr.code == 204) { return }
            let rawURL = (nsErr.userInfo[NSURLErrorFailingURLStringErrorKey] as? String)
                ?? (nsErr.userInfo[NSURLErrorFailingURLErrorKey] as? URL)?.absoluteString
                ?? webView.url?.absoluteString
                ?? parent.url.absoluteString
            guard let failingURL = URL(string: rawURL),
                  let scheme = failingURL.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { return }

            let host = failingURL.host ?? rawURL
            let isOnion = host.lowercased().hasSuffix(".onion")
            let isLight = ThemePalette.isLight
            let bg = isLight ? "#F5F5F7" : (parent.settings.pureOLEDBlack ? "#000000" : "#111114")
            let cardBg = isLight ? "#FFFFFF" : (parent.settings.pureOLEDBlack ? "#0E0E10" : "#1C1C1F")
            let fg = isLight ? "#111114" : "#F5F5F7"
            let muted = isLight ? "#6E6E73" : "#98989D"
            let border = isLight ? "rgba(0,0,0,0.08)" : "rgba(255,255,255,0.10)"
            let accent = parent.tor.phase.isConnected ? "#7C5CFF" : "#0A84FF"

            let esc: (String) -> String = { s in
                s.replacingOccurrences(of: "&", with: "&amp;")
                    .replacingOccurrences(of: "<", with: "&lt;")
                    .replacingOccurrences(of: ">", with: "&gt;")
                    .replacingOccurrences(of: "\"", with: "&quot;")
                    .replacingOccurrences(of: "'", with: "&#39;")
            }

            let titleText = isOnion
                ? L10n.t("Не удалось открыть .onion", "Could not open .onion")
                : L10n.t("Страница не загрузилась", "Page failed to load")

            let hintText: String
            if isOnion && !parent.tor.phase.isConnected {
                hintText = L10n.t(
                    "Чтобы открыть .onion-сайт, включите Tor через значок щита снизу.",
                    "Turn on Tor via the shield icon below to open .onion sites."
                )
            } else if isOnion {
                hintText = L10n.t(
                    "Onion-сервис сейчас медлит или недоступен. Откройте щит снизу → «Тест» канала или смените цепочку / мосты.",
                    "The onion service timed out or is unreachable. Open the shield menu to test the circuit or switch bridges."
                )
            } else if parent.tor.phase.isConnected {
                hintText = L10n.t(
                    "Канал Tor мог застрять. Попробуйте повторить или сменить цепочку в меню щита.",
                    "The Tor circuit may have stalled. Try again or rotate the circuit in the shield menu."
                )
            } else {
                hintText = L10n.t(
                    "Проверьте соединение или адрес сайта и попробуйте ещё раз.",
                    "Check your connection or the address and try again."
                )
            }

            let retryLabel = L10n.t("Повторить", "Try Again")
            let html = """
            <!doctype html>
            <html lang="ru">
            <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
            <title>\(esc(host))</title>
            <style>
              * { box-sizing: border-box; }
              body {
                margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center;
                padding: 24px 20px 110px; background: \(bg); color: \(fg);
                font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
              }
              .card {
                width: 100%; max-width: 380px; background: \(cardBg); border: 1px solid \(border);
                border-radius: 22px; padding: 24px 22px; text-align: center;
              }
              .badge {
                width: 48px; height: 48px; border-radius: 14px; margin: 0 auto 14px;
                display: flex; align-items: center; justify-content: center;
                background: \(isOnion ? "rgba(124,92,255,0.16)" : "rgba(255,69,58,0.14)");
                color: \(isOnion ? "#8B70FF" : "#FF453A"); font-size: 22px; font-weight: 700;
              }
              h1 { margin: 0 0 6px; font-size: 19px; font-weight: 700; letter-spacing: -0.3px; }
              .host {
                margin: 0 0 12px; font-size: 13px; color: \(muted);
                word-break: break-all; font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              }
              .hint { margin: 0 0 12px; font-size: 14.5px; line-height: 1.42; color: \(fg); opacity: 0.9; }
              .err {
                margin: 0 0 18px; font-size: 12px; line-height: 1.35; color: \(muted);
                padding: 9px 11px; border-radius: 12px; background: \(isLight ? "rgba(0,0,0,0.04)" : "rgba(255,255,255,0.05)");
              }
              a.btn {
                display: inline-block; width: 100%; padding: 13px 16px; border-radius: 14px;
                background: \(accent); color: #fff; text-decoration: none;
                font-size: 15.5px; font-weight: 600;
              }
            </style>
            </head>
            <body>
              <div class="card">
                <div class="badge">\(isOnion ? "🧅" : "!")</div>
                <h1>\(esc(titleText))</h1>
                <div class="host">\(esc(host))</div>
                <p class="hint">\(esc(hintText))</p>
                <div class="err">\(esc(nsErr.localizedDescription)) (\(nsErr.code))</div>
                <a class="btn" href="\(esc(failingURL.absoluteString))">\(esc(retryLabel))</a>
              </div>
            </body>
            </html>
            """
            webView.loadHTMLString(html, baseURL: failingURL)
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
                    self.parent.settings.recordBlockedEvent(1)
                    self.parent.store.showToast(L10n.t("Заблокирован рекламный редирект", "Ad redirect blocked"), symbol: "hand.raised.fill", style: .info)
                }
                return nil
            }
            Task { @MainActor in self.parent.store.newTab(scope: self.parent.tab.scope, url: url, makeActive: true) }
            return nil
        }

        func webView(_ webView: WKWebView, contextMenuConfigurationForElement elementInfo: WKContextMenuElementInfo, completionHandler: @escaping (UIContextMenuConfiguration?) -> Void) {
            guard let linkURL = elementInfo.linkURL else { completionHandler(nil); return }
            lastContextMenuAt = Date()
            let linkIsImage = ["jpg", "jpeg", "png", "webp", "gif", "avif", "heic", "bmp"].contains(linkURL.pathExtension.lowercased())
            let freshTouched = (Date().timeIntervalSince(lastTouchedImageAt) < 1.5) ? lastTouchedImageURL : nil
            let imageURL: URL? = linkIsImage ? linkURL : freshTouched
            let cfg = UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self, weak webView] _ in
                var items: [UIMenuElement] = []
                if let imgURL = imageURL {
                    items.append(UIAction(title: L10n.t("Сохранить в галерею", "Save to Photos"), image: UIImage(systemName: "square.and.arrow.down.on.square")) { _ in
                        guard let self, let webView else { return }
                        self.saveImageToGallery(imgURL, from: webView)
                    })
                }
                items.append(UIAction(title: L10n.t("В новой вкладке", "Open in New Tab"), image: UIImage(systemName: "plus.square.on.square")) { _ in
                    guard let self else { return }
                    Task { @MainActor in self.parent.store.newTab(scope: self.parent.tab.scope, url: linkURL, makeActive: false) }
                })
                items.append(UIAction(title: L10n.t("В приватную папку", "Send to Private Folder"), image: UIImage(systemName: "lock.fill")) { _ in
                    guard let self else { return }
                    Task { @MainActor in self.parent.store.moveTabToVault(linkURL) }
                })
                items.append(UIAction(title: L10n.t("Скопировать ссылку", "Copy Link"), image: UIImage(systemName: "doc.on.doc")) { _ in
                    UIPasteboard.general.string = linkURL.absoluteString
                    Task { @MainActor in Haptics.light() }
                })
                if let imgURL = imageURL {
                    items.append(UIAction(title: L10n.t("Сохранить в Файлы", "Save to Files"), image: UIImage(systemName: "folder")) { _ in
                        guard let self, let webView else { return }
                        self.saveImageToFiles(imgURL, from: webView)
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
