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
        var nodes = document.querySelectorAll('div[style*="z-index"], a[style*="z-index"], div[onclick][style*="position"]');
        for (var i = 0; i < nodes.length && i < 60; i++) {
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
      setTimeout(purgeOverlays, 750);
      setTimeout(purgeOverlays, 2400);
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
            html.has-cookie-banner, body.cookie-modal-open, body.modal-open { overflow: auto !important; }
          `;
          (document.head || document.documentElement).appendChild(style);
        })();
        """
    }

    // Advanced Video HUD Script (auto-open on play, double-tap ±10s, playback speed, PiP)
    static let videoEnhancerScriptSource: String = #"""
    (function() {
      if (window.__darkOnionVideoHUD) return;
      window.__darkOnionVideoHUD = true;
      function notifyVideo(kind) {
        try { window.webkit.messageHandlers.darkOnionStats.postMessage(kind); } catch(e) {}
      }
      document.addEventListener('play', function(e) {
        if (e.target && e.target.tagName === 'VIDEO') notifyVideo({ videoPlay: true });
      }, true);
      document.addEventListener('playing', function(e) {
        if (e.target && e.target.tagName === 'VIDEO') notifyVideo({ videoPlay: true });
      }, true);
      document.addEventListener('click', function(e) {
        if (e.target && (e.target.tagName === 'VIDEO' || (e.target.closest && e.target.closest('video')))) {
          notifyVideo({ videoTouch: true });
        }
      }, true);
      document.addEventListener('dblclick', function(e) {
        var v = document.querySelector('video');
        if (!v) return;
        var mid = window.innerWidth / 2;
        if (e.clientX < mid * 0.85) { v.currentTime = Math.max(0, v.currentTime - 10); notifyVideo({ videoTouch: true }); }
        else if (e.clientX > mid * 1.15) { v.currentTime = Math.min(v.duration || 99999, v.currentTime + 10); notifyVideo({ videoTouch: true }); }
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
      // Universal Video Stream Sniffer (MP4 / WebM / MOV / M4V / HLS .m3u8)
      var seenVideos = {};
      function reportVideo(rawUrl, hint) {
        try {
          if (!rawUrl || typeof rawUrl !== 'string') return;
          if (rawUrl.indexOf('blob:') === 0 || rawUrl.indexOf('data:') === 0) return;
          var abs = new URL(rawUrl, location.href).href;
          if (seenVideos[abs]) return;
          if (!/\.(mp4|m3u8|webm|mov|m4v)(\?|$|#)/i.test(abs)) return;
          seenVideos[abs] = true;
          notifyVideo({
            detectedVideo: {
              url: abs,
              title: document.title || location.hostname || 'Video',
              host: location.hostname || '',
              hint: hint || ''
            }
          });
        } catch(e) {}
      }
      function scanVideos() {
        var nodes = document.querySelectorAll('video, video source, source[type*="video"], a[href*=".mp4"], a[href*=".m3u8"]');
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          if (el.tagName === 'VIDEO') {
            attachPlayerButton(el);
          }
          var q = (el.videoHeight ? (el.videoHeight + 'p') : (el.getAttribute('label') || el.getAttribute('size') || ''));
          reportVideo(el.currentSrc || el.src || el.getAttribute('src') || el.getAttribute('href'), q);
        }
      }
      window.__darkOnionScanVideos = scanVideos;
      setTimeout(scanVideos, 900);
      setTimeout(scanVideos, 2800);
      // Lightweight throttled observer for SPA video players
      var pendingScan = null;
      if (window.MutationObserver && document.documentElement) {
        var mo = new MutationObserver(function(muts) {
          for (var i = 0; i < muts.length; i++) {
            var added = muts[i].addedNodes;
            if (!added || !added.length) continue;
            for (var j = 0; j < added.length; j++) {
              var n = added[j];
              if (n.nodeType === 1 && (n.tagName === 'VIDEO' || (n.querySelector && n.querySelector('video')))) {
                if (!pendingScan) {
                  pendingScan = setTimeout(function() { pendingScan = null; scanVideos(); }, 900);
                }
                return;
              }
            }
          }
        });
        mo.observe(document.documentElement, { childList: true, subtree: true });
      }
      var origFetch = window.fetch;
      if (origFetch) {
        window.fetch = function(input) {
          try {
            var u = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
            reportVideo(u, '');
          } catch(e) {}
          return origFetch.apply(this, arguments);
        };
      }
      var origOpen = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function(method, url) {
        try { reportVideo(String(url || ''), ''); } catch(e) {}
        return origOpen.apply(this, arguments);
      };
      document.addEventListener('loadedmetadata', function(e) {
        if (e.target && e.target.tagName === 'VIDEO') {
          var q = e.target.videoHeight ? (e.target.videoHeight + 'p') : '';
          reportVideo(e.target.currentSrc || e.target.src, q);
          attachPlayerButton(e.target);
        }
      }, true);
      function attachPlayerButton(video) {
        try {
          if (!video || video.__doHasDlBtn) return;
          var host = video.parentElement;
          if (!host || host.querySelector('.__do-dl-btn')) return;
          var rect = video.getBoundingClientRect();
          if (rect.width < 140 || rect.height < 90) return;
          video.__doHasDlBtn = true;
          if (window.getComputedStyle(host).position === 'static') host.style.position = 'relative';
          var btn = document.createElement('button');
          btn.type = 'button';
          btn.className = '__do-dl-btn';
          btn.setAttribute('aria-label', 'Download video');
          btn.style.cssText = 'position:absolute;top:10px;right:10px;z-index:2147483000;width:34px;height:34px;border-radius:17px;border:0.75px solid rgba(255,255,255,0.24);background:rgba(16,16,20,0.68);backdrop-filter:blur(12px);-webkit-backdrop-filter:blur(12px);display:flex;align-items:center;justify-content:center;padding:0;cursor:pointer;opacity:0.88;';
          btn.innerHTML = '<svg width="17" height="17" viewBox="0 0 24 24" fill="none"><path d="M12 4.5v10.5M7.8 11.2l4.2 4.2 4.2-4.2M5.5 19.2h13" stroke="#FFFFFF" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>';
          btn.addEventListener('click', function(ev) {
            ev.preventDefault();
            ev.stopPropagation();
            scanVideos();
            notifyVideo({ openVideoDownloader: true });
          }, true);
          host.appendChild(btn);
        } catch(e) {}
      }
      document.addEventListener('playing', function(e) {
        if (e.target && e.target.tagName === 'VIDEO') attachPlayerButton(e.target);
      }, true);
    })();
    """#

    // Highest-resolution image resolver for long-press -> «Сохранить в галерею» (original quality)
    static let imageContextScriptSource: String = #"""
    (function() {
      if (window.__darkOnionImgCtx) return;
      window.__darkOnionImgCtx = true;
      function bestFromSrcset(srcset) {
        if (!srcset) return null;
        var bestUrl = null, bestScore = -1;
        var parts = srcset.split(',');
        for (var i = 0; i < parts.length; i++) {
          var seg = parts[i].trim().split(/\s+/);
          if (!seg[0]) continue;
          var score = 1;
          if (seg[1]) {
            var v = parseFloat(seg[1]);
            if (seg[1].endsWith('w')) score = v || 1;
            else if (seg[1].endsWith('x')) score = (v || 1) * 1000;
          }
          if (score >= bestScore) { bestScore = score; bestUrl = seg[0]; }
        }
        return bestUrl;
      }
      function isImgHref(u) {
        return /\.(jpe?g|png|webp|gif|avif|heic|bmp|tiff?)(\?|$|#)/i.test(u || '');
      }
      function resolveBestImage(el, includeComputedBg) {
        if (!el) return null;
        var img = (el.tagName === 'IMG') ? el : (el.closest ? el.closest('img') : null);
        if (!img && el.querySelector && includeComputedBg) img = el.querySelector('img');
        if (img) {
          var link = img.closest ? img.closest('a[href]') : null;
          if (link && isImgHref(link.href)) {
            return { url: link.href, alt: img.alt || '' };
          }
          var pic = img.closest ? img.closest('picture') : null;
          if (pic) {
            var sources = pic.querySelectorAll('source[srcset]');
            for (var s = 0; s < sources.length; s++) {
              var cand = bestFromSrcset(sources[s].getAttribute('srcset'));
              if (cand) try { return { url: new URL(cand, location.href).href, alt: img.alt || '' }; } catch(e) {}
            }
          }
          var attrs = ['data-original', 'data-full', 'data-hires', 'data-zoom-image', 'data-large', 'data-src', 'data-lazy-src'];
          for (var a = 0; a < attrs.length; a++) {
            var val = img.getAttribute(attrs[a]);
            if (val && /^https?:\/\//i.test(val)) return { url: val, alt: img.alt || '' };
          }
          var fromSet = bestFromSrcset(img.getAttribute('srcset'));
          if (fromSet) {
            try { return { url: new URL(fromSet, location.href).href, alt: img.alt || '' }; } catch(e) {}
          }
          var raw = img.currentSrc || img.src || '';
          if (raw && !raw.startsWith('data:')) {
            try { return { url: new URL(raw, location.href).href, alt: img.alt || '' }; } catch(e) {}
          }
        }
        if (includeComputedBg) {
          try {
            var cur = el;
            for (var d = 0; d < 3 && cur; d++) {
              var bg = window.getComputedStyle(cur).backgroundImage || '';
              var m = bg.match(/url\(["']?(https?:\/\/[^"')]+)["']?\)/i);
              if (m && m[1]) return { url: m[1], alt: '' };
              cur = cur.parentElement;
            }
          } catch(e) {}
        }
        return null;
      }
      window.__darkOnionImageAt = function(x, y) {
        var el = document.elementFromPoint(x, y);
        var res = resolveBestImage(el, true);
        return res ? res.url : null;
      };
      // Zero getComputedStyle on touchstart to prevent layout thrashing during scrolling!
      function track(e) {
        var t = e.target;
        var res = resolveBestImage(t, e.type === 'contextmenu');
        window.__darkOnionLastTouchedImage = res ? res.url : null;
        if (res && res.url) {
          try { window.webkit.messageHandlers.darkOnionStats.postMessage({ touchedImage: res.url }); } catch(err) {}
        }
      }
      document.addEventListener('touchstart', track, { capture: true, passive: true });
      document.addEventListener('contextmenu', track, { capture: true, passive: true });
    })();
    """#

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
            img, video, picture, canvas, svg, [style*="background-image"] { filter: invert(1) hue-rotate(180deg) !important; }
          `;
          (document.head || document.documentElement).appendChild(style);
        })();
        """
    }

    // Main-frame only login form detection & safe React/Vue-compatible autofill
    static let passwordFormScriptSource: String = """
    (function() {
      if (window.__darkOnionPwdHook) return;
      window.__darkOnionPwdHook = true;
      function send(payload) {
        try { window.webkit.messageHandlers.darkOnionStats.postMessage(payload); } catch(e) {}
      }
      function findUserField(root, pwInput) {
        var inputs = (root || document).querySelectorAll('input');
        var candidate = null;
        for (var i = 0; i < inputs.length; i++) {
          var el = inputs[i];
          if (el === pwInput) break;
          var t = (el.type || 'text').toLowerCase();
          if (t === 'email' || t === 'text' || t === 'tel' || el.autocomplete === 'username') {
            if (el.offsetParent !== null || el.value) candidate = el;
          }
        }
        return candidate;
      }
      function setNativeValue(el, value) {
        if (!el) return;
        var proto = window.HTMLInputElement && window.HTMLInputElement.prototype;
        var desc = proto ? Object.getOwnPropertyDescriptor(proto, 'value') : null;
        if (desc && desc.set) desc.set.call(el, value);
        else el.value = value;
        el.dispatchEvent(new Event('input', { bubbles: true }));
        el.dispatchEvent(new Event('change', { bubbles: true }));
      }
      document.addEventListener('focusin', function(e) {
        var t = e.target;
        if (t && t.tagName === 'INPUT' && (t.type || '').toLowerCase() === 'password') {
          send({ passwordFieldFocused: true });
        }
      }, true);
      document.addEventListener('focusout', function(e) {
        var t = e.target;
        if (t && t.tagName === 'INPUT' && (t.type || '').toLowerCase() === 'password') {
          setTimeout(function() {
            var a = document.activeElement;
            if (!a || a.tagName !== 'INPUT' || (a.type || '').toLowerCase() !== 'password') {
              send({ passwordFieldFocused: false });
            }
          }, 220);
        }
      }, true);
      document.addEventListener('submit', function(e) {
        try {
          var form = e.target;
          if (!form || !form.querySelector) return;
          var pw = form.querySelector('input[type="password"]');
          if (!pw || !pw.value || pw.value.length < 1) return;
          var uf = findUserField(form, pw);
          send({
            passwordSubmitted: {
              host: location.hostname || '',
              username: uf ? (uf.value || '').trim() : '',
              password: pw.value
            }
          });
        } catch(err) {}
      }, true);
      window.__darkOnionFillLogin = function(user, pass) {
        var pw = document.activeElement && document.activeElement.type === 'password'
          ? document.activeElement
          : document.querySelector('input[type="password"]');
        if (!pw) return false;
        var root = pw.form || document;
        var uf = findUserField(root, pw);
        if (uf && user) setNativeValue(uf, user);
        setNativeValue(pw, pass || '');
        return true;
      };
    })();
    """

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
