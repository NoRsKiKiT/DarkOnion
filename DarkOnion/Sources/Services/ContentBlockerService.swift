import Foundation
import WebKit

@MainActor
final class ContentBlockerService {
    static let shared = ContentBlockerService()
    private(set) var compiledRuleList: WKContentRuleList?
    private let ruleIdentifier = "DarkOnionTrackerBlockerV1"

    private init() {}

    func loadRuleList() async -> WKContentRuleList? {
        if let compiledRuleList { return compiledRuleList }
        guard let store = WKContentRuleListStore.default() else { return nil }
        if let existing = try? await store.contentRuleList(forIdentifier: ruleIdentifier) {
            self.compiledRuleList = existing
            return existing
        }
        guard let json = Self.trackerRulesJSON else { return nil }
        do {
            let list = try await store.compileContentRuleList(forIdentifier: ruleIdentifier, encodedContentRuleList: json)
            self.compiledRuleList = list
            return list
        } catch {
            return nil
        }
    }

    // Embedded lightweight tracker, analytics, popunder & crypto-miner rule list
    static let trackerDomains: [String] = [
        "doubleclick.net", "googlesyndication.com", "google-analytics.com", "googletagmanager.com",
        "googleadservices.com", "facebook.net", "connect.facebook.net", "scorecardresearch.com",
        "mc.yandex.ru", "an.yandex.ru", "top-fwz1.mail.ru", "counter.yadro.ru",
        "adservice.google.com", "adnxs.com", "taboola.com", "outbrain.com",
        "criteo.com", "criteo.net", "pubmatic.com", "rubiconproject.com",
        "openx.net", "casalemedia.com", "popads.net", "popcash.net",
        "propellerads.com", "exoclick.com", "juicyads.com", "trafficjunky.net",
        "trafficstars.com", "ero-advertising.com", "coinhive.com", "cryptoloot.pro",
        "hotjar.com", "mixpanel.com", "amplitude.com", "segment.io", "sentry.io",
        "bugsnag.com", "fullstory.com", "clarity.ms", "tiktokv.com", "ads-twitter.com"
    ]

    private static var trackerRulesJSON: String? {
        var rules: [[String: Any]] = trackerDomains.map { domain in
            let escaped = NSRegularExpression.escapedPattern(for: domain)
            return [
                "trigger": [
                    "url-filter": "^https?://([^/]+\\.)?\(escaped)(:|/|$)",
                    "load-type": ["third-party"]
                ],
                "action": ["type": "block"]
            ]
        }
        rules.append([
            "trigger": ["url-filter": ".*(popunder|clickunder|coin-hive|cryptonight).*"],
            "action": ["type": "block"]
        ])
        guard let data = try? JSONSerialization.data(withJSONObject: rules, options: []) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // OLED Pure Black CSS injection preserving images, comics & videos
    static func forceDarkOLEDUserScriptSource(dimmer: Double) -> String {
        let clampedDim = max(0.0, min(0.75, dimmer))
        let brightness = String(format: "%.2f", 1.0 - clampedDim)
        return """
        (function() {
          if (document.getElementById('darkonion-oled-style')) return;
          var style = document.createElement('style');
          style.id = 'darkonion-oled-style';
          style.textContent = `
            html {
              background: #000 !important;
              filter: invert(0.92) hue-rotate(180deg) brightness(\(brightness)) !important;
            }
            img, video, picture, canvas, svg, [style*="background-image"] {
              filter: invert(1) hue-rotate(180deg) brightness(\(brightness)) !important;
            }
            ::-webkit-scrollbar { width: 4px; height: 4px; background: #000; }
            ::-webkit-scrollbar-thumb { background: #333; border-radius: 2px; }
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
      var domains = ['doubleclick.net','google-analytics.com','googletagmanager.com','mc.yandex.ru','facebook.net','popads.net','exoclick.com','juicyads.com','trafficjunky.net','taboola.com','outbrain.com'];
      var count = 0;
      function notify(n) {
        try { window.webkit.messageHandlers.darkOnionStats.postMessage({ blocked: n }); } catch(e) {}
      }
      window.fetch = function(input) {
        var url = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
        for (var i = 0; i < domains.length; i++) {
          if (url.indexOf(domains[i]) !== -1) {
            count++;
            notify(1);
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
