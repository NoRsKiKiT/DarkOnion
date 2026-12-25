import Foundation
import WebKit

@MainActor
final class ContentBlockerService {
    static let shared = ContentBlockerService()
    private var cachedLists: [AdBlockMode: WKContentRuleList] = [:]

    private init() {}

    func cachedRuleList(mode: AdBlockMode) -> WKContentRuleList? {
        cachedLists[mode]
    }

    func loadRuleList(mode: AdBlockMode) async -> WKContentRuleList? {
        guard mode != .off else { return nil }
        if let existing = cachedLists[mode] { return existing }
        guard let store = WKContentRuleListStore.default() else { return nil }
        let identifier = "DarkOnionBlocker_\(mode.rawValue)_v2"
        if let compiled = try? await store.contentRuleList(forIdentifier: identifier) {
            cachedLists[mode] = compiled
            return compiled
        }
        guard let json = Self.buildRulesJSON(mode: mode) else { return nil }
        do {
            let compiled = try await store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json)
            cachedLists[mode] = compiled
            return compiled
        } catch {
            return nil
        }
    }

    static let standardTrackerDomains: [String] = [
        "doubleclick.net", "googlesyndication.com", "google-analytics.com", "googletagmanager.com",
        "googleadservices.com", "facebook.net", "connect.facebook.net", "scorecardresearch.com",
        "mc.yandex.ru", "an.yandex.ru", "top-fwz1.mail.ru", "counter.yadro.ru",
        "adservice.google.com", "adnxs.com", "taboola.com", "outbrain.com",
        "criteo.com", "criteo.net", "pubmatic.com", "rubiconproject.com",
        "openx.net", "casalemedia.com", "hotjar.com", "mixpanel.com",
        "amplitude.com", "segment.io", "sentry.io", "bugsnag.com",
        "fullstory.com", "clarity.ms", "tiktokv.com", "ads-twitter.com"
    ]

    static let premiumAdAndAdultPopupDomains: [String] = [
        "popads.net", "popcash.net", "propellerads.com", "exoclick.com", "exosrv.com",
        "juicyads.com", "trafficjunky.net", "trafficstars.com", "ero-advertising.com",
        "coinhive.com", "cryptoloot.pro", "adsterra.com", "highrevenuegate.com",
        "clickadu.com", "hilltopads.net", "adcash.com", "plugrush.com", "bongacams.com",
        "chaturbate.com", "stripchat.com", "adxpansion.com", "tsyndicate.com", "realsrv.com",
        "magsrv.com", "a.realsrv.com", "syndication.exosrv.com", "onclickads.net",
        "adskeeper.com", "mgid.com", "revcontent.com", "zergnet.com", "adtelligent.com",
        "cleverwebserver.com", "twinrdsrv.com", "bidgear.com", "pubfuture.com", "pushame.com",
        "dolohen.com", "deloton.com", "pushwhy.com", "go.onclasrv.com", "whourl.com",
        "onclkds.com", "acscdn.com", "alwingulla.com", "highperformanceformat.com"
    ]

    private static func buildRulesJSON(mode: AdBlockMode) -> String? {
        var domains = standardTrackerDomains
        if mode == .premium {
            domains.append(contentsOf: premiumAdAndAdultPopupDomains)
        }
        var rules: [[String: Any]] = domains.map { domain in
            let escaped = NSRegularExpression.escapedPattern(for: domain)
            return [
                "trigger": [
                    "url-filter": "^https?://([^/]+\\.)?\(escaped)(:|/|$)",
                    "load-type": mode == .premium ? ["third-party", "first-party"] : ["third-party"]
                ],
                "action": ["type": "block"]
            ]
        }

        if mode == .premium {
            rules.append([
                "trigger": ["url-filter": ".*(popunder|clickunder|popup|interstitial|adserver|coin-hive|cryptonight|banner[-_]?ad|preroll[-_]?ad).*"],
                "action": ["type": "block"]
            ])
            // Cosmetic hiding like AdBlock Premium
            rules.append([
                "trigger": ["url-filter": ".*"],
                "action": [
                    "type": "css-display-none",
                    "selector": ".ad-banner, .adsbox, .popunder, .adsbygoogle, [id^='google_ads_'], [class*='ad-container'], [class*='banner-ad'], [class*='sponsor-box'], .exo-ipp, .tj-banner, .juicyads, .ad-overlay, .video-ad-overlay"
                ]
            ])
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rules, options: []) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // Anti-Redirect & Anti-Popup Shield (stops sneaky window.open / click-hijack tabs on comic & video pages!)
    static let antiRedirectScriptSource: String = """
    (function() {
      if (window.__darkOnionAntiRedirect) return;
      window.__darkOnionAntiRedirect = true;
      var origOpen = window.open;
      window.open = function(url, name, specs) {
        try {
          if (url && typeof url === 'string') {
            var u = new URL(url, location.href);
            if (u.host && u.host !== location.host) {
              try { window.webkit.messageHandlers.darkOnionStats.postMessage({ redirect: 1 }); } catch(e) {}
              return null;
            }
          }
        } catch(e) {}
        return origOpen ? origOpen.apply(this, arguments) : null;
      };
      // Remove invisible full-screen click-hijack overlays frequently placed over video players / page arrows
      function purgeOverlays() {
        var nodes = document.querySelectorAll('a[target="_blank"], div[onclick], div[style*="z-index: 2147483647"], div[style*="z-index:999999"]');
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          var cs = window.getComputedStyle(el);
          if ((cs.position === 'fixed' || cs.position === 'absolute') && parseInt(cs.zIndex || '0', 10) > 9999) {
            var rect = el.getBoundingClientRect();
            if (rect.width > window.innerWidth * 0.7 && rect.height > window.innerHeight * 0.5 && (el.innerText || '').trim().length < 8) {
              el.remove();
              try { window.webkit.messageHandlers.darkOnionStats.postMessage({ redirect: 1 }); } catch(e) {}
            }
          }
        }
      }
      setTimeout(purgeOverlays, 700);
      setTimeout(purgeOverlays, 2200);
    })();
    """

    // Safari-style Cookie Banner & Age-Gate Hider
    static func cookieBannerScriptSource(mode: CookieBannerMode) -> String {
        guard mode != .off else { return "" }
        let strictExtra = mode == .strict
            ? ", [class*='age-gate'], [id*='age-gate'], [class*='over18'], [id*='disclaimer-overlay'], [class*='modal-backdrop']"
            : ""
        return """
        (function() {
          if (window.__darkOnionCookieHide) return;
          window.__darkOnionCookieHide = true;
          var style = document.createElement('style');
          style.textContent = `
            #onetrust-consent-sdk, #CybotCookiebotDialog, .cc-window, .cookie-banner, .cookie-consent,
            [id*="cookie-banner"], [class*="cookie-banner"], [id*="gdpr"], [class*="gdpr"],
            [aria-label*="cookie" i], [aria-label*="consent" i]\(strictExtra) {
              display: none !important;
              visibility: hidden !important;
              pointer-events: none !important;
            }
            html, body { overflow: auto !important; position: static !important; }
          `;
          (document.head || document.documentElement).appendChild(style);
        })();
        """
    }

    // Advanced Video HUD Script (double-tap ±10s, playback speed, PiP)
    static let videoEnhancerScriptSource: String = """
    (function() {
      if (window.__darkOnionVideoHUD) return;
      window.__darkOnionVideoHUD = true;
      document.addEventListener('dblclick', function(e) {
        var v = document.querySelector('video');
        if (!v) return;
        var mid = window.innerWidth / 2;
        if (e.clientX < mid * 0.85) { v.currentTime = Math.max(0, v.currentTime - 10); }
        else if (e.clientX > mid * 1.15) { v.currentTime = Math.min(v.duration || 99999, v.currentTime + 10); }
      });
      window.__darkOnionSetSpeed = function(rate) {
        var vs = document.querySelectorAll('video');
        for (var i = 0; i < vs.length; i++) vs[i].playbackRate = rate;
        return vs.length;
      };
      window.__darkOnionSeek = function(delta) {
        var v = document.querySelector('video');
        if (v) v.currentTime = Math.max(0, Math.min(v.duration || 99999, v.currentTime + delta));
      };
      window.__darkOnionTogglePiP = function() {
        var v = document.querySelector('video');
        if (!v) return false;
        if (v.webkitSetPresentationMode) {
          v.webkitSetPresentationMode(v.webkitPresentationMode === 'picture-in-picture' ? 'inline' : 'picture-in-picture');
          return true;
        }
        return false;
      };
    })();
    """

    static func forceDarkOLEDUserScriptSource(dimmer: Double) -> String {
        let clampedDim = max(0.0, min(0.75, dimmer))
        let brightness = String(format: "%.2f", 1.0 - clampedDim)
        return """
        (function() {
          if (document.getElementById('darkonion-oled-style')) return;
          var style = document.createElement('style');
          style.id = 'darkonion-oled-style';
          style.textContent = `
            html { background: #000 !important; filter: invert(0.92) hue-rotate(180deg) brightness(\(brightness)) !important; }
            img, video, picture, canvas, svg, [style*="background-image"] { filter: invert(1) hue-rotate(180deg) brightness(\(brightness)) !important; }
          `;
          (document.head || document.documentElement).appendChild(style);
        })();
        """
    }

    static let trackerCounterScriptSource: String = """
    (function() {
      if (window.__darkOnionTrackerHook) return;
      window.__darkOnionTrackerHook = true;
      var origFetch = window.fetch;
      if (!origFetch) return;
      var domains = ['doubleclick.net','google-analytics.com','googletagmanager.com','mc.yandex.ru','facebook.net','popads.net','exoclick.com','juicyads.com','trafficjunky.net','taboola.com','outbrain.com','adsterra.com','propellerads.com'];
      window.fetch = function(input) {
        var url = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
        for (var i = 0; i < domains.length; i++) {
          if (url.indexOf(domains[i]) !== -1) {
            try { window.webkit.messageHandlers.darkOnionStats.postMessage({ blocked: 1 }); } catch(e) {}
            return Promise.reject(new Error('Blocked by DarkOnion'));
          }
        }
        return origFetch.apply(this, arguments);
      };
    })();
    """

    static let readerModeExtractScript: String = """
    (function() {
      var title = document.title || '';
      var root = document.querySelector('article') || document.querySelector('main') || document.body;
      var paras = [];
      if (root) {
        var nodes = root.querySelectorAll('h1, h2, h3, p, li, blockquote');
        for (var i = 0; i < nodes.length && paras.length < 400; i++) {
          var t = (nodes[i].innerText || '').trim();
          if (t.length > 2) paras.push(nodes[i].tagName.toLowerCase() + '::' + t);
        }
      }
      return JSON.stringify({ title: title, blocks: paras });
    })();
    """
}
