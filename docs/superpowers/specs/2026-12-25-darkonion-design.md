# DarkOnion — Design Specification

## Intent
Personal iOS privacy browser (`DarkOnion`) in authentic iOS Safari & Liquid Glass style, Russian-first UI, OLED Pure Black (`#000000`) with smoked-titanium minimalism, built-in Tor + Pluggable Transports (`obfs4`, `WebTunnel`, `Snowflake`), live RU bridges auto-updater & TCP ping tester, Telegram-style glossy squircle icons, deep personalization, and a Face ID–protected `porno` tab folder optimized for organizing large numbers of comics and videos.

## Distribution & Target
- Native **SwiftUI + UIKit/WebKit** (`iOS 17.0+`), compiled with **Xcode 26.6** (`macos-26` GitHub Actions runner) using **XcodeGen** (`project.yml`).
- Outputs unsigned **`DarkOnion.ipa`** packaged for **Sideloadly** (no paid Network Extension entitlements required).
- Adaptive layout engine tuned for **iPhone 12 mini / 13 mini (375pt)**, **iPhone 12–17 standard/Pro (390–402pt)**, **Plus / Air / Pro Max (428–440pt)**, and iPad split/landscape.

## Core Design Decisions
1. **Home Page (`StartPageView`)**:
   - No top status banner, no "Недавно закрытые" section.
   - Header: bold `DarkOnion` left + circular glass Settings button right.
   - **`Избранное ›`**: 4-column borderless grid of glossy Telegram-style squircle icons — `DuckDuckGo` (`.onion`, default search), `Torch`, `Ahmia`, `Haystak`, `Brave`, `Wikipedia`, `+ Добавить`.
   - **`Отчёт Tor ›`**: single wide smoked-glass card with status ring, latency (`мс`), active bridge/mode, blocked trackers count, and smooth latency sparkline. Tapping opens the full **`TorControlSheet`**.
   - **Bottom Liquid Glass Bar**: single floating row — circular `‹` back button | capsule (`Tor` shield-onion status icon + `Запрос или .onion` + mic/reload button) | circular Tabs button. Uses native `.glassEffect` on iOS 26+ with bespoke smoked-titanium specular glass fallback on iOS 17–25.
2. **Tor & Bridges (`TorManager`, `BridgeStore`, `BridgePingService`)**:
   - `iCepa/Tor.framework` (`409.18.1`, product `CTor`) + `tladesignz/IPtProxy` (`5.10.0`, product `IPtProxy`).
   - Modes: `Авто (Умный)`, `Поверх VPN (Прямой)`, `Мосты (РФ / DPI)`, `Свой SOCKS5 прокси`.
   - Fail-closed WebKit routing via `WKWebsiteDataStore.proxyConfigurations` (`ProxyConfiguration(socksv5Proxy:)`), bumping `proxyGeneration` on every route change so WebKit recreates web content processes with zero IP/DNS leaks.
   - Built-in RU bridge seed (`bridges_ru.txt`) auto-updated from resilient mirrors (GitLab RAW → GitHub RAW → Tor Moat → custom user URL), plus manual paste/import/export.
   - Real TCP latency tester (`NWConnection`) that parses real WebTunnel endpoints from `url=https://...` (avoiding `2001:db8::` placeholders) and auto-selects top live fastest bridges.
3. **Private Vault Folder (`porno`)**:
   - Hidden from Start Page; accessible strictly inside Tab Switcher behind **Face ID / Passcode** (`LAContext`).
   - Auto-locks and blurs app switcher snapshot when backgrounded.
   - Optimized for 100+ pages: filters (`Все`, `Комиксы`, `Видео`, `Избранное`, custom collections), auto-type detection, sorting, instant search, grid/list toggle, duplicate cleanup, isolated `WKWebsiteDataStore`.
4. **Settings (`SettingsView`)**:
   - Telegram-style grouped OLED cards with glossy gradient squircle icons and submenus for Network/Tor/Bridges/VPN, General, Tabs & Vault, Privacy & Content Blocker, OLED Pure Black & Theme, Wallpapers & Glass, Alternate App Icons & Gestures, Bookmarks & Downloads, Diagnostics.
5. **Performance & Stability**:
   - Lazy `WKWebView` pool (max 5 live webviews; snapshots suspended tabs) for zero-lag scrolling across 100+ tabs.
   - Compiled `WKContentRuleList` ad & tracker blocker tracking live blocked counter.
   - Force Dark OLED CSS injection (preserving images/video), Reader Mode, Find in Page, Desktop UA toggle, Downloads Manager, Voice Search, QR Scanner.
