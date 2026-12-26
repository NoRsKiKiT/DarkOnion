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

    // In-Player Video Download Button & Exact Stream Binder (always on, no floating HUD capsule)
    static let videoEnhancerScriptSource: String = #"""
    (function() {
      if (window.__darkOnionVideoHUD) return;
      window.__darkOnionVideoHUD = true;
      function notifyVideo(kind) {
        try { window.webkit.messageHandlers.darkOnionStats.postMessage(kind); } catch(e) {}
      }
      // Per-video exact binding (never mix sibling/recommended videos from the page!)
      var lastActiveVideo = null;
      var lastStreamByHint = [];
      var mediaExtRe = /\.(mp4|m3u8|webm|mov|m4v)(\?|$|#)/i;
      var streamHintRe = /(\.mp4|\.m3u8|\.webm|\.mov|\.m4v|\/videoplayback|\/hls\/|\/manifest\.m3u8|\/master\.m3u8|\/get_file\/)/i;
      var nonMediaRe = /\.(jpe?g|png|gif|webp|avif|svg|ico|css|js|mjs|woff2?|ttf|json|vtt|srt)(\?|$|#)/i;
      function isDirectMediaUrl(u) {
        return mediaExtRe.test(u || '');
      }
      function toHttpUrl(rawUrl) {
        try {
          if (!rawUrl || typeof rawUrl !== 'string') return null;
          var trimmed = rawUrl.trim();
          if (!trimmed || trimmed.indexOf('blob:') === 0 || trimmed.indexOf('data:') === 0 || trimmed.indexOf('javascript:') === 0) return null;
          var abs = new URL(trimmed, location.href).href;
          return /^https?:\/\//i.test(abs) ? abs : null;
        } catch(e) { return null; }
      }
      function normalizeMediaUrl(rawUrl, allowExtensionless) {
        var abs = toHttpUrl(rawUrl);
        if (!abs) return null;
        if (isDirectMediaUrl(abs)) return abs;
        if (allowExtensionless && !nonMediaRe.test(abs)) return abs;
        return null;
      }
      function rememberStreamUrl(rawUrl) {
        var abs = toHttpUrl(rawUrl);
        if (!abs || nonMediaRe.test(abs)) return;
        if (!streamHintRe.test(abs)) return;
        for (var i = lastStreamByHint.length - 1; i >= 0; i--) {
          if (lastStreamByHint[i] === abs) { lastStreamByHint.splice(i, 1); }
        }
        lastStreamByHint.push(abs);
        if (lastStreamByHint.length > 12) lastStreamByHint.shift();
      }
      function scanPerformanceResources() {
        var found = [];
        try {
          if (window.performance && performance.getEntriesByType) {
            var entries = performance.getEntriesByType('resource') || [];
            for (var i = entries.length - 1; i >= 0 && found.length < 10; i--) {
              var e = entries[i];
              var name = e && e.name ? e.name : '';
              if (!name || nonMediaRe.test(name)) continue;
              if (streamHintRe.test(name) || e.initiatorType === 'video' || e.initiatorType === 'media') {
                found.push(name);
              }
            }
          }
        } catch(e) {}
        return found;
      }
      function fileBaseTitle(urlStr) {
        try {
          var p = new URL(urlStr, location.href).pathname.split('/').pop() || '';
          p = decodeURIComponent(p.replace(/\.(mp4|m3u8|webm|mov|m4v)$/i, ''));
          p = p.replace(/[_-]+/g, ' ').trim();
          return (p.length >= 3 && p.length <= 80) ? p : '';
        } catch(e) { return ''; }
      }
      function extractTitle(video, primaryUrl) {
        try {
          var attrs = [video.getAttribute('title'), video.getAttribute('aria-label'), video.getAttribute('data-title')];
          for (var i = 0; i < attrs.length; i++) {
            var a = (attrs[i] || '').trim();
            if (a.length >= 2) return a.slice(0, 90);
          }
          var card = video.closest ? video.closest('article, [class*="video"], [class*="player"], [class*="card"], [class*="item"], section') : null;
          if (card) {
            var h = card.querySelector('h1, h2, h3, [class*="title"], [class*="caption"]');
            var ht = h ? (h.textContent || '').trim().replace(/\s+/g, ' ') : '';
            if (ht.length >= 2 && ht.length <= 100) return ht;
          }
          var pageH1 = document.querySelector('h1');
          var h1t = pageH1 ? (pageH1.textContent || '').trim().replace(/\s+/g, ' ') : '';
          if (h1t.length >= 2 && h1t.length <= 100) return h1t;
          if (primaryUrl) {
            var bt = fileBaseTitle(primaryUrl);
            if (bt) return bt;
          }
        } catch(e) {}
        return (document.title || location.hostname || 'Video').slice(0, 90);
      }
      function qualityHintFromEl(el, video) {
        var q = (el && (el.getAttribute('label') || el.getAttribute('data-quality') || el.getAttribute('data-res') || el.getAttribute('size'))) || '';
        if (q && /^\d+$/.test(q)) q = q + 'p';
        if (!q && video && video.videoHeight) q = video.videoHeight + 'p';
        return String(q || '').trim();
      }
      function extractVideoPayload(video) {
        if (!video) return null;
        var seen = {};
        var variants = [];
        function pushVar(rawUrl, hint, allowExtensionless) {
          var abs = normalizeMediaUrl(rawUrl, !!allowExtensionless);
          if (!abs || seen[abs]) return;
          seen[abs] = true;
          variants.push({ url: abs, hint: hint || '' });
        }
        // 1) Inspect THIS <video> element (direct src + common data-* attributes, allowing extensionless CDN URLs)
        var direct = video.currentSrc || video.src || video.getAttribute('src') || '';
        var ownHint = video.videoHeight ? (video.videoHeight + 'p') : qualityHintFromEl(video, video);
        pushVar(direct, ownHint, true);
        var dataAttrs = ['data-src', 'data-video-src', 'data-mp4', 'data-hls', 'data-file', 'data-url', 'data-hd-src', 'data-sd-src'];
        for (var d = 0; d < dataAttrs.length; d++) {
          var dv = video.getAttribute ? video.getAttribute(dataAttrs[d]) : null;
          if (dv) pushVar(dv, ownHint, true);
        }
        // 2) Inspect THIS <video>'s OWN child <source> tags
        if (video.querySelectorAll) {
          var srcs = video.querySelectorAll('source');
          for (var i = 0; i < srcs.length; i++) {
            var s = srcs[i];
            var rawS = s.src || s.getAttribute('src') || s.getAttribute('data-src') || '';
            pushVar(rawS, qualityHintFromEl(s, video), true);
          }
        }
        // 3) Fallback for MSE/blob players or JS-loaded players without DOM src
        if (variants.length === 0) {
          var candidates = [];
          for (var k = lastStreamByHint.length - 1; k >= 0; k--) candidates.push(lastStreamByHint[k]);
          var perfHits = scanPerformanceResources();
          for (var p = 0; p < perfHits.length; p++) candidates.push(perfHits[p]);
          if (candidates.length > 0) {
            var best = candidates[0];
            for (var m = 0; m < candidates.length; m++) {
              if (/\.m3u8(\?|$|#)/i.test(candidates[m])) { best = candidates[m]; break; }
            }
            pushVar(best, ownHint, true);
          }
        }
        if (variants.length === 0) return null;
        var primary = variants[0];
        var title = extractTitle(video, primary.url);
        return {
          url: primary.url,
          title: title,
          host: location.hostname || '',
          hint: primary.hint || ownHint || '',
          variants: variants
        };
      }
      function scoreVideo(v) {
        var r = v.getBoundingClientRect();
        if (r.width < 120 || r.height < 80) return -1;
        var visW = Math.max(0, Math.min(r.right, window.innerWidth) - Math.max(r.left, 0));
        var visH = Math.max(0, Math.min(r.bottom, window.innerHeight) - Math.max(r.top, 0));
        var area = visW * visH;
        if (!v.paused && !v.ended) area += 10000000;
        if (v === lastActiveVideo) area += 500000;
        return area;
      }
      function pickActiveVideoElement() {
        if (lastActiveVideo && lastActiveVideo.isConnected && !lastActiveVideo.paused && !lastActiveVideo.ended) {
          return lastActiveVideo;
        }
        var vs = document.querySelectorAll('video');
        var best = null, bestScore = -1;
        for (var i = 0; i < vs.length; i++) {
          var sc = scoreVideo(vs[i]);
          if (sc > bestScore) { bestScore = sc; best = vs[i]; }
        }
        return best || (lastActiveVideo && lastActiveVideo.isConnected ? lastActiveVideo : null);
      }
      window.__darkOnionPickActiveVideo = function() {
        var v = pickActiveVideoElement();
        var payload = extractVideoPayload(v);
        notifyVideo({ openVideoDownloader: true, selectedVideo: payload });
        return !!payload;
      };
      // On-demand fallback stream scanner (only when user taps "Find streams on page")
      window.__darkOnionListAllVideos = function() {
        var seen = {};
        var results = [];
        function add(rawUrl, title, hint) {
          var abs = toHttpUrl(rawUrl);
          if (!abs || nonMediaRe.test(abs) || seen[abs]) return;
          seen[abs] = true;
          results.push({ url: abs, title: (title || document.title || location.hostname || 'Video').slice(0, 90), host: location.hostname || '', hint: hint || '' });
        }
        var vs = document.querySelectorAll('video');
        for (var i = 0; i < vs.length; i++) {
          var p = extractVideoPayload(vs[i]);
          if (p && p.variants) {
            for (var j = 0; j < p.variants.length; j++) add(p.variants[j].url, p.title, p.variants[j].hint);
          }
        }
        for (var k = lastStreamByHint.length - 1; k >= 0; k--) {
          add(lastStreamByHint[k], fileBaseTitle(lastStreamByHint[k]) || document.title, '');
        }
        var perf = scanPerformanceResources();
        for (var q = 0; q < perf.length; q++) {
          add(perf[q], fileBaseTitle(perf[q]) || document.title, '');
        }
        var anchors = document.querySelectorAll('a[href*=".mp4"], a[href*=".m3u8"], a[href*=".webm"], a[href*=".mov"]');
        for (var a = 0; a < anchors.length && results.length < 20; a++) {
          add(anchors[a].href, (anchors[a].textContent || '').trim() || fileBaseTitle(anchors[a].href), '');
        }
        notifyVideo({ allVideoStreams: results.slice(0, 20) });
        return results.length;
      };
      function scanVideos() {
        if (!document.querySelectorAll) return;
        var videos = document.querySelectorAll('video');
        for (var i = 0; i < videos.length; i++) {
          attachPlayerButton(videos[i]);
        }
      }
      window.__darkOnionScanVideos = scanVideos;
      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', scanVideos, { once: true });
      }
      setTimeout(scanVideos, 800);
      setTimeout(scanVideos, 2400);
      // Lightweight throttled observer for SPA video players
      var pendingScan = null;
      function attachObserver() {
        if (!window.MutationObserver || !document.documentElement) return;
        var mo = new MutationObserver(function(muts) {
          for (var i = 0; i < muts.length; i++) {
            var added = muts[i].addedNodes;
            if (!added || !added.length) continue;
            for (var j = 0; j < added.length; j++) {
              var n = added[j];
              if (n.nodeType === 1 && (n.tagName === 'VIDEO' || (n.querySelector && n.querySelector('video')))) {
                if (!pendingScan) {
                  pendingScan = setTimeout(function() { pendingScan = null; scanVideos(); }, 700);
                }
                return;
              }
            }
          }
        });
        mo.observe(document.documentElement, { childList: true, subtree: true });
      }
      if (document.documentElement) attachObserver();
      else document.addEventListener('DOMContentLoaded', attachObserver, { once: true });

      var origFetch = window.fetch;
      if (origFetch) {
        window.fetch = function(input) {
          try {
            var u = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
            rememberStreamUrl(u);
          } catch(e) {}
          return origFetch.apply(this, arguments);
        };
      }
      var origOpen = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function(method, url) {
        try { rememberStreamUrl(String(url || '')); } catch(e) {}
        return origOpen.apply(this, arguments);
      };
      document.addEventListener('play', function(e) {
        if (e.target && e.target.tagName === 'VIDEO') {
          lastActiveVideo = e.target;
          attachPlayerButton(e.target);
        }
      }, true);
      document.addEventListener('loadedmetadata', function(e) {
        if (e.target && e.target.tagName === 'VIDEO') {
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
          btn.style.cssText = 'position:absolute;top:10px;right:10px;z-index:2147483000;width:34px;height:34px;border-radius:17px;border:0.75px solid rgba(255,255,255,0.24);background:rgba(16,16,20,0.68);backdrop-filter:blur(12px);-webkit-backdrop-filter:blur(12px);display:flex;align-items:center;justify-content:center;padding:0;cursor:pointer;opacity:0.90;';
          btn.innerHTML = '<svg width="17" height="17" viewBox="0 0 24 24" fill="none"><path d="M12 4.5v10.5M7.8 11.2l4.2 4.2 4.2-4.2M5.5 19.2h13" stroke="#FFFFFF" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>';
          btn.addEventListener('click', function(ev) {
            ev.preventDefault();
            ev.stopPropagation();
            lastActiveVideo = video;
            var payload = extractVideoPayload(video);
            notifyVideo({ openVideoDownloader: true, selectedVideo: payload });
          }, true);
          host.appendChild(btn);
        } catch(e) {}
      }
      function findBestPiPVideo() {
        var vs = document.querySelectorAll ? document.querySelectorAll('video') : [];
        for (var i = 0; i < vs.length; i++) {
          if (!vs[i].paused && !vs[i].ended && vs[i].readyState >= 2) return vs[i];
        }
        if (lastActiveVideo && lastActiveVideo.readyState >= 1) return lastActiveVideo;
        return vs.length ? vs[0] : null;
      }
      function findBestMediaElement() {
        var vs = document.querySelectorAll ? document.querySelectorAll('video, audio') : [];
        for (var i = 0; i < vs.length; i++) {
          if (!vs[i].paused && !vs[i].ended) return vs[i];
        }
        if (lastActiveVideo) return lastActiveVideo;
        return vs.length ? vs[0] : null;
      }
      function emitMediaState(el) {
        try {
          if (!el) return;
          var t = (document.title || location.hostname || 'DarkOnion').trim();
          var host = location.hostname || '';
          var dur = isFinite(el.duration) ? el.duration : 0;
          var cur = isFinite(el.currentTime) ? el.currentTime : 0;
          notifyVideo({ mediaPlaybackState: { playing: !el.paused && !el.ended, title: t, host: host, duration: dur, currentTime: cur } });
        } catch(e) {}
      }
      var lastMediaEmit = 0;
      document.addEventListener('timeupdate', function(e) {
        var tag = e.target && e.target.tagName;
        if (tag !== 'VIDEO' && tag !== 'AUDIO') return;
        var now = Date.now();
        if (now - lastMediaEmit < 1200) return;
        lastMediaEmit = now;
        emitMediaState(e.target);
      }, true);
      document.addEventListener('pause', function(e) {
        var tag = e.target && e.target.tagName;
        if (tag === 'VIDEO' || tag === 'AUDIO') emitMediaState(e.target);
      }, true);
      document.addEventListener('ended', function(e) {
        var tag = e.target && e.target.tagName;
        if (tag === 'VIDEO' || tag === 'AUDIO') emitMediaState(e.target);
      }, true);
      function enablePiPAttrs(video) {
        try {
          video.disablePictureInPicture = false;
          video.setAttribute('playsinline', '');
          video.setAttribute('webkit-playsinline', '');
          video.setAttribute('autopictureinpicture', '');
        } catch(e) {}
      }
      window.__darkOnionSeek = function(delta) {
        var m = findBestMediaElement();
        if (!m) return false;
        try { m.currentTime = Math.max(0, (m.currentTime || 0) + (delta || 0)); emitMediaState(m); return true; } catch(e) { return false; }
      };
      window.__darkOnionMediaSeekTo = function(sec) {
        var m = findBestMediaElement();
        if (!m) return false;
        try { m.currentTime = Math.max(0, sec || 0); emitMediaState(m); return true; } catch(e) { return false; }
      };
      window.__darkOnionSetSpeed = function(rate) {
        var m = findBestMediaElement();
        if (!m) return false;
        try { m.playbackRate = Math.max(0.25, Math.min(4.0, rate || 1.0)); return true; } catch(e) { return false; }
      };
      window.__darkOnionMediaPlay = function() {
        var m = findBestMediaElement();
        if (!m) return false;
        try { var p = m.play(); if (p && p.catch) p.catch(function(){}); emitMediaState(m); return true; } catch(e) { return false; }
      };
      window.__darkOnionMediaPause = function() {
        var m = findBestMediaElement();
        if (!m) return false;
        try { m.pause(); emitMediaState(m); return true; } catch(e) { return false; }
      };
      window.__darkOnionMediaToggle = function() {
        var m = findBestMediaElement();
        if (!m) return false;
        try {
          if (m.paused) { var p = m.play(); if (p && p.catch) p.catch(function(){}); }
          else { m.pause(); }
          emitMediaState(m);
          return true;
        } catch(e) { return false; }
      };
      window.__darkOnionTogglePiP = function() {
        var v = findBestPiPVideo();
        if (!v) return false;
        enablePiPAttrs(v);
        try {
          if (typeof v.webkitSetPresentationMode === 'function') {
            var next = v.webkitPresentationMode === 'picture-in-picture' ? 'inline' : 'picture-in-picture';
            v.webkitSetPresentationMode(next);
            return true;
          }
          if (document.pictureInPictureElement) {
            document.exitPictureInPicture();
            return true;
          }
          if (typeof v.requestPictureInPicture === 'function') {
            v.requestPictureInPicture().catch(function(){});
            return true;
          }
        } catch(e) {}
        return false;
      };
      window.__darkOnionEnterPiPIfPlaying = function() {
        var vs = document.querySelectorAll ? document.querySelectorAll('video') : [];
        var v = null;
        for (var i = 0; i < vs.length; i++) {
          if (!vs[i].paused && !vs[i].ended && vs[i].readyState >= 2) { v = vs[i]; break; }
        }
        if (!v) return false;
        enablePiPAttrs(v);
        try {
          if (typeof v.webkitSetPresentationMode === 'function' && v.webkitPresentationMode !== 'picture-in-picture') {
            v.webkitSetPresentationMode('picture-in-picture');
            return true;
          }
          if (!document.pictureInPictureElement && typeof v.requestPictureInPicture === 'function') {
            v.requestPictureInPicture().catch(function(){});
            return true;
          }
        } catch(e) {}
        return false;
      };
      document.addEventListener('playing', function(e) {
        if (e.target && (e.target.tagName === 'VIDEO' || e.target.tagName === 'AUDIO')) {
          if (e.target.tagName === 'VIDEO') {
            lastActiveVideo = e.target;
            enablePiPAttrs(e.target);
            attachPlayerButton(e.target);
          }
          emitMediaState(e.target);
        }
      }, true);
    })();
    """#

    // WebRTC STUN IP-leak guard (prevents exposing real IP even over VPN/Tor)
    static let blockWebRTCScriptSource: String = #"""
    (function() {
      if (window.__doWebRTCBlocked) return;
      window.__doWebRTCBlocked = true;
      var noop = function() { return Promise.reject(new DOMException('WebRTC blocked', 'NotAllowedError')); };
      try {
        Object.defineProperty(window, 'RTCPeerConnection', { value: undefined, configurable: true, writable: false });
        Object.defineProperty(window, 'webkitRTCPeerConnection', { value: undefined, configurable: true, writable: false });
        Object.defineProperty(window, 'mozRTCPeerConnection', { value: undefined, configurable: true, writable: false });
        if (navigator.mediaDevices && navigator.mediaDevices.getUserMedia) {
          navigator.mediaDevices.getUserMedia = noop;
        }
      } catch(e) {}
    })();
    """#

    // Safari-style Fast Webpage + Continuous Comic-Scroll Image Translator
    static func livePageTranslateScriptSource(target: String = "ru") -> String {
        let allowed = ["ru", "en", "uk", "de", "es"]
        let safeTarget = allowed.contains(target) ? target : "ru"
        let codeUpper = safeTarget.uppercased()
        return #"""
        (function() {
          var targetLang = "\#(safeTarget)";
          var codeLabel = "\#(codeUpper)";
          if (window.__doTranslateActive) {
            window.__doRestoreOriginal && window.__doRestoreOriginal();
            return 'restored';
          }
          window.__doTranslateActive = true;
          window.__doOrigTextNodes = [];
          window.__doSeenNodes = new WeakSet();
          window.__doTranslatedImgs = new Set();
          window.__doWaitingImgs = new WeakSet();
          window.__doTextBatchSeq = 0;
          window.__doPendingBatches = 0;
          window.__doBatchMap = {};

          function notify(payload) {
            try { window.webkit.messageHandlers.darkOnionStats.postMessage(payload); } catch(e) {}
          }

          var pill = document.getElementById('darkonion-translate-pill');
          function updatePill() {
            if (!pill) return;
            if (window.__doPendingBatches > 0) {
              pill.textContent = codeLabel + ' • ' + (targetLang === 'en' ? 'Translating…' : 'Перевод…');
            } else {
              pill.textContent = codeLabel + ' • ' + (targetLang === 'en' ? 'Original' : 'Оригинал');
            }
          }
          if (!pill) {
            pill = document.createElement('button');
            pill.id = 'darkonion-translate-pill';
            pill.type = 'button';
            pill.style.cssText = 'position:fixed;top:14px;right:14px;z-index:2147483640;padding:7px 13px;border-radius:18px;border:0.75px solid rgba(255,255,255,0.28);background:rgba(18,18,22,0.82);backdrop-filter:blur(14px);-webkit-backdrop-filter:blur(14px);color:#fff;font:600 12px -apple-system,sans-serif;box-shadow:0 6px 20px rgba(0,0,0,0.32);cursor:pointer;transition:opacity 0.2s ease;';
            pill.addEventListener('click', function() {
              window.__doRestoreOriginal && window.__doRestoreOriginal();
            });
            (document.body || document.documentElement).appendChild(pill);
            updatePill();
          }

          window.__doApplyTextBatch = function(batchId, translatedArray) {
            if (!window.__doTranslateActive) return;
            var nodes = window.__doBatchMap[batchId];
            if (nodes && translatedArray) {
              for (var i = 0; i < nodes.length && i < translatedArray.length; i++) {
                if (translatedArray[i]) nodes[i].nodeValue = translatedArray[i];
              }
            }
            delete window.__doBatchMap[batchId];
            window.__doPendingBatches = Math.max(0, (window.__doPendingBatches || 1) - 1);
            updatePill();
          };

          window.__doApplyImageOverlay = function(imgUrl, blocks) {
            if (!window.__doTranslateActive || !blocks || !blocks.length) return;
            var imgs = document.querySelectorAll('img');
            for (var i = 0; i < imgs.length; i++) {
              var img = imgs[i];
              var src = img.currentSrc || img.src || '';
              if (src !== imgUrl) continue;
              var host = img.parentElement;
              if (!host) continue;
              if (window.getComputedStyle(host).position === 'static') host.style.position = 'relative';
              var existing = host.querySelectorAll('.__do-ocr-layer');
              for (var k = existing.length - 1; k >= 0; k--) {
                if (existing[k].getAttribute('data-src') === imgUrl) existing[k].remove();
              }
              var w = img.offsetWidth || img.getBoundingClientRect().width;
              var h = img.offsetHeight || img.getBoundingClientRect().height;
              if (w < 120 || h < 80) continue;
              var layer = document.createElement('div');
              layer.className = '__do-ocr-layer';
              layer.setAttribute('data-src', imgUrl);
              layer.style.cssText = 'position:absolute;top:' + img.offsetTop + 'px;left:' + img.offsetLeft + 'px;width:' + w + 'px;height:' + h + 'px;pointer-events:none;overflow:hidden;z-index:2147482000;';
              for (var j = 0; j < blocks.length; j++) {
                var b = blocks[j];
                if (!b || !b.t) continue;
                var padX = Math.max(0.010, b.w * 0.06);
                var padY = Math.max(0.008, b.h * 0.08);
                var lx = Math.max(0, (b.x - padX)) * 100;
                var ty = Math.max(0, (b.y - padY)) * 100;
                var bw = Math.min(100 - lx, (b.w + padX * 2) * 100);
                var bh = Math.min(100 - ty, (b.h + padY * 2) * 100);
                var boxPxW = (bw / 100) * w;
                var boxPxH = (bh / 100) * h;
                var area = Math.max(100, boxPxW * boxPxH);
                var estFont = Math.sqrt(area / Math.max(1, b.t.length * 0.62));
                var pxH = Math.max(8.5, Math.min(17.5, estFont));
                var bgCol = b.bg || '#FFFFFF';
                var fgCol = b.fg || '#111111';
                var box = document.createElement('div');
                box.textContent = b.t;
                box.style.cssText = 'position:absolute;left:' + lx + '%;top:' + ty + '%;width:' + bw + '%;min-height:' + bh + '%;display:flex;align-items:center;justify-content:center;text-align:center;background:' + bgCol + ';color:' + fgCol + ';border-radius:6px;padding:2px 3px;box-sizing:border-box;font:700 ' + pxH.toFixed(1) + 'px/1.12 -apple-system,sans-serif;overflow-wrap:break-word;box-shadow:0 0 3px ' + bgCol + ';';
                layer.appendChild(box);
              }
              host.appendChild(layer);
            }
          };

          window.__doRestoreOriginal = function() {
            window.__doTranslateActive = false;
            var saved = window.__doOrigTextNodes || [];
            for (var i = 0; i < saved.length; i++) {
              try { saved[i].node.nodeValue = saved[i].orig; } catch(e) {}
            }
            window.__doOrigTextNodes = [];
            window.__doBatchMap = {};
            window.__doPendingBatches = 0;
            var layers = document.querySelectorAll('.__do-ocr-layer');
            for (var j = 0; j < layers.length; j++) layers[j].remove();
            var p = document.getElementById('darkonion-translate-pill');
            if (p) p.remove();
            if (window.__doImgObserver) { window.__doImgObserver.disconnect(); window.__doImgObserver = null; }
            if (window.__doMutObserver) { window.__doMutObserver.disconnect(); window.__doMutObserver = null; }
            if (window.__doScrollHandler) { window.removeEventListener('scroll', window.__doScrollHandler); window.__doScrollHandler = null; }
            notify({ pageTranslateState: false });
          };

          var skipTags = { SCRIPT:1, STYLE:1, NOSCRIPT:1, CODE:1, PRE:1, TEXTAREA:1, INPUT:1, SELECT:1, SVG:1 };

          function dispatchBatches(ordered, firstSize, nextSize) {
            if (!ordered.length) return;
            var pos = 0;
            var step = firstSize;
            while (pos < ordered.length) {
              var slice = ordered.slice(pos, pos + step);
              pos += step;
              step = nextSize;
              var bNodes = [], bTexts = [];
              for (var t = 0; t < slice.length; t++) {
                bNodes.push(slice[t].node);
                bTexts.push(slice[t].text);
              }
              var bid = ++window.__doTextBatchSeq;
              window.__doBatchMap[bid] = bNodes;
              window.__doPendingBatches++;
              notify({ translatePageBatch: { id: bid, texts: bTexts, target: targetLang } });
            }
            updatePill();
          }

          function scanRoots(roots, useViewportPriority) {
            if (!window.__doTranslateActive || !roots || !roots.length) return;
            var vh = window.innerHeight || 844;
            var visibleItems = [], offscreenItems = [];
            for (var rIdx = 0; rIdx < roots.length; rIdx++) {
              var root = roots[rIdx];
              if (!root || (root.nodeType !== 1 && root.nodeType !== 3 && root.nodeType !== 9)) continue;
              if (root.nodeType === 3) {
                var tp = root.parentElement;
                if (!tp || skipTags[tp.tagName] || window.__doSeenNodes.has(root)) continue;
                var tv = (root.nodeValue || '').trim();
                if (tv.length < 2 || tv.length > 1600) continue;
                window.__doSeenNodes.add(root);
                window.__doOrigTextNodes.push({ node: root, orig: root.nodeValue });
                visibleItems.push({ node: root, text: root.nodeValue });
                continue;
              }
              var walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null);
              var n;
              while ((n = walker.nextNode())) {
                if (window.__doSeenNodes.has(n)) continue;
                var parent = n.parentElement;
                if (!parent || skipTags[parent.tagName] || parent.id === 'darkonion-translate-pill' || (parent.closest && parent.closest('.__do-ocr-layer'))) continue;
                var raw = n.nodeValue || '';
                var val = raw.trim();
                if (val.length < 2 || val.length > 1600) continue;
                var letMatch = val.match(/[A-Za-z\u00C0-\u024F\u0400-\u04FF\u3040-\u30FF\u4E00-\u9FFF\uAC00-\uD7AF]/g);
                if (!letMatch || letMatch.length < 2) continue;
                if (targetLang === 'ru' || targetLang === 'uk') {
                  var cyr = val.match(/[\u0400-\u04FF]/g);
                  if (cyr && (cyr.length / letMatch.length) > 0.72) continue;
                }
                window.__doSeenNodes.add(n);
                window.__doOrigTextNodes.push({ node: n, orig: raw });
                var entry = { node: n, text: raw };
                if (useViewportPriority && parent.getBoundingClientRect) {
                  var rect = parent.getBoundingClientRect();
                  if (rect.bottom >= -150 && rect.top <= vh + 350) visibleItems.push(entry);
                  else offscreenItems.push(entry);
                } else {
                  visibleItems.push(entry);
                }
                if (window.__doOrigTextNodes.length >= 2200) break;
              }
            }
            var ordered = visibleItems.concat(offscreenItems);
            // Send first viewport batch compactly for instant Safari-like feel, then larger parallel chunks
            dispatchBatches(ordered, useViewportPriority ? 22 : 44, 48);
          }

          function tryCanvasDataURL(img) {
            try {
              if (!img.complete || img.naturalWidth < 130 || img.naturalHeight < 95) return null;
              var maxW = 1400;
              var scale = Math.min(1, maxW / img.naturalWidth);
              var cw = Math.max(1, Math.round(img.naturalWidth * scale));
              var ch = Math.max(1, Math.round(img.naturalHeight * scale));
              var c = document.createElement('canvas');
              c.width = cw; c.height = ch;
              var ctx = c.getContext('2d');
              if (!ctx) return null;
              ctx.drawImage(img, 0, 0, cw, ch);
              var dataUrl = c.toDataURL('image/jpeg', 0.80);
              if (dataUrl && dataUrl.length < 780000) return dataUrl;
            } catch(e) {}
            return null;
          }

          function queueImage(img) {
            try {
              if (!window.__doTranslateActive || !img) return;
              var u = img.currentSrc || img.src || '';
              if (!u || !/^https?:\/\//i.test(u)) return;
              if (window.__doTranslatedImgs.has(u)) return;
              if (!img.complete || img.naturalWidth < 10) {
                if (!window.__doWaitingImgs.has(img)) {
                  window.__doWaitingImgs.add(img);
                  img.addEventListener('load', function() { queueImage(img); }, { once: true });
                }
                return;
              }
              var r = img.getBoundingClientRect();
              if (r.width < 130 || r.height < 95) return;
              window.__doTranslatedImgs.add(u);
              var b64 = tryCanvasDataURL(img);
              notify({ translateImageURL: { url: u, target: targetLang, dataURL: b64 || '' } });
            } catch(e) {}
          }

          function scanVisibleImages() {
            if (!window.__doTranslateActive) return;
            var vh = window.innerHeight || 844;
            var imgs = document.querySelectorAll('img');
            for (var i = 0; i < imgs.length; i++) {
              var r = imgs[i].getBoundingClientRect();
              if (r.bottom >= -250 && r.top <= vh + 1000) {
                queueImage(imgs[i]);
              }
              if (window.__doImgObserver && !imgs[i].__doObserved) {
                imgs[i].__doObserved = true;
                window.__doImgObserver.observe(imgs[i]);
              }
            }
          }

          if (window.IntersectionObserver) {
            window.__doImgObserver = new IntersectionObserver(function(entries) {
              for (var k = 0; k < entries.length; k++) {
                if (entries[k].isIntersecting) queueImage(entries[k].target);
              }
            }, { rootMargin: '1000px' });
          }

          var scrollTimer = null;
          window.__doScrollHandler = function() {
            if (scrollTimer) return;
            scrollTimer = setTimeout(function() {
              scrollTimer = null;
              scanVisibleImages();
            }, 220);
          };
          window.addEventListener('scroll', window.__doScrollHandler, { passive: true });

          // Incremental MutationObserver: only scans added nodes (never re-walks full DOM!)
          if (window.MutationObserver) {
            var pendingRoots = [];
            var mutTimer = null;
            window.__doMutObserver = new MutationObserver(function(mutations) {
              for (var i = 0; i < mutations.length; i++) {
                var m = mutations[i];
                if (m.type === 'childList' && m.addedNodes) {
                  for (var j = 0; j < m.addedNodes.length; j++) {
                    var node = m.addedNodes[j];
                    if (node.id === 'darkonion-translate-pill' || (node.classList && node.classList.contains('__do-ocr-layer'))) continue;
                    pendingRoots.push(node);
                  }
                } else if (m.type === 'attributes' && m.target && m.target.tagName === 'IMG') {
                  queueImage(m.target);
                }
              }
              if (mutTimer || !pendingRoots.length) return;
              mutTimer = setTimeout(function() {
                mutTimer = null;
                var batch = pendingRoots.splice(0, 60);
                scanRoots(batch, false);
                scanVisibleImages();
              }, 260);
            });
            window.__doMutObserver.observe(document.body || document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['src', 'srcset'] });
          }

          scanRoots([document.body || document.documentElement], true);
          scanVisibleImages();
          notify({ pageTranslateState: true });
          return 'started';
        })();
        """#
    }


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
      function isVideoOrControl(el, x, y) {
        if (el) {
          if (el.tagName === 'VIDEO') return true;
          if (el.closest && (el.closest('video') || el.closest('.__do-dl-btn'))) return true;
        }
        if (typeof x === 'number' && typeof y === 'number' && document.querySelectorAll) {
          var vs = document.querySelectorAll('video');
          for (var i = 0; i < vs.length; i++) {
            var r = vs[i].getBoundingClientRect();
            if (r.width >= 60 && r.height >= 40 && x >= r.left && x <= r.right && y >= r.top && y <= r.bottom) {
              return true;
            }
          }
        }
        return false;
      }
      function resolveBestImage(el, includeComputedBg) {
        if (!el) return null;
        if (isVideoOrControl(el, null, null)) return null;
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
        if (isVideoOrControl(el, x, y)) return null;
        var res = resolveBestImage(el, true);
        return res ? res.url : null;
      };
      // Zero getComputedStyle on touchstart to prevent layout thrashing during scrolling!
      function track(e) {
        var t = e.target;
        var touch = (e.touches && e.touches[0]) ? e.touches[0] : null;
        if (isVideoOrControl(t, touch ? touch.clientX : e.clientX, touch ? touch.clientY : e.clientY)) {
          window.__darkOnionLastTouchedImage = null;
          try { window.webkit.messageHandlers.darkOnionStats.postMessage({ touchedImage: '' }); } catch(err) {}
          return;
        }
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
