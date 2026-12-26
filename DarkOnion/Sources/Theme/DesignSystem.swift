import SwiftUI
import UIKit

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6: (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        case 3: (r, g, b) = (((int >> 8) & 0xF) * 17, ((int >> 4) & 0xF) * 17, (int & 0xF) * 17)
        default: (r, g, b) = (255, 255, 255)
        }
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: 1)
    }
}

// MARK: - 3-Mode Theme Palette (Light / Dark / OLED Pure Black)

@MainActor
enum ThemePalette {
    static var currentMode: AppThemeMode { AppSettings.shared.themeMode }
    static var isLight: Bool { currentMode == .light }

    static func background(mode: AppThemeMode? = nil) -> Color {
        switch mode ?? currentMode {
        case .light: return Color(hex: "F5F5F7")
        case .dark: return Color(hex: "111116")
        case .oled: return Color.black
        }
    }

    static func background(pureOLED: Bool) -> Color {
        if isLight { return Color(hex: "F5F5F7") }
        return pureOLED ? Color.black : Color(hex: "111116")
    }

    static func surface(mode: AppThemeMode? = nil) -> Color {
        switch mode ?? currentMode {
        case .light: return Color.white.opacity(0.92)
        case .dark: return Color(hex: "1B1B22")
        case .oled: return Color(hex: "0E0E12")
        }
    }

    static func surface(pureOLED: Bool) -> Color {
        if isLight { return Color.white.opacity(0.92) }
        return pureOLED ? Color(hex: "0E0E12") : Color(hex: "1B1B22")
    }

    static func surfaceElevated(pureOLED: Bool) -> Color {
        if isLight { return Color(hex: "E9EBF0") }
        return pureOLED ? Color(hex: "16161C") : Color(hex: "25252E")
    }

    static func hairline() -> Color {
        isLight ? Color.black.opacity(0.10) : Color.white.opacity(0.11)
    }

    static func primaryText(highContrast: Bool) -> Color {
        if isLight { return highContrast ? Color.black : Color(hex: "1C1C1E") }
        return highContrast ? Color.white : Color(hex: "F3F4F6")
    }

    static func secondaryText(highContrast: Bool) -> Color {
        if isLight { return highContrast ? Color(hex: "4B5563") : Color(hex: "6B7280") }
        return highContrast ? Color(hex: "B8BCC8") : Color(hex: "8E929E")
    }

    static let online = Color(hex: "34D399")
    static let warning = Color(hex: "FBBF24")
    static let danger = Color(hex: "F87171")

    static var colorScheme: ColorScheme {
        isLight ? .light : .dark
    }

    static func uiWeight(base: Font.Weight = .regular) -> Font.Weight {
        let level = AppSettings.shared.uiFontWeightLevel
        switch level {
        case 0:
            switch base {
            case .bold, .heavy, .black: return .semibold
            case .semibold: return .medium
            case .medium: return .regular
            default: return .light
            }
        case 2:
            switch base {
            case .ultraLight, .thin, .light: return .regular
            case .regular: return .medium
            case .medium: return .semibold
            case .semibold: return .bold
            default: return base
            }
        default:
            return base
        }
    }

    static func uiFont(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: AppSettings.shared.scaledUIFontSize(size), weight: uiWeight(base: weight), design: design)
    }
}

// MARK: - Live Mini-iPhone Personalization Preview

struct LiveThemeMiniPreview: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject private var wpCache = WallpaperImageCache.shared

    var body: some View {
        let isLight = settings.themeMode == .light
        let fg: Color = isLight ? .black : .white
        let secondary: Color = isLight ? Color(hex: "4B5563") : Color(hex: "B8BCC8")
        let cardBg: Color = isLight ? Color.white.opacity(0.76) : Color.black.opacity(settings.glassOpacity * 0.65)
        let borderCol: Color = isLight ? Color.black.opacity(0.10) : Color.white.opacity(0.18)

        HStack {
            Spacer()
            ZStack {
                if settings.wallpaper == .customPhoto,
                   !settings.customWallpaperPath.isEmpty,
                   let img = WallpaperImageCache.shared.image(forPath: settings.customWallpaperPath) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else if settings.wallpaper != .pureBlack {
                    Image(settings.wallpaper.rawValue).resizable().scaledToFill()
                } else {
                    ThemePalette.background(mode: settings.themeMode)
                }

                LinearGradient(
                    colors: isLight
                        ? [Color.white.opacity(0.28), Color.clear, Color.white.opacity(0.32)]
                        : [Color.black.opacity(0.30), Color.black.opacity(0.12), Color.black.opacity(0.45)],
                    startPoint: .top, endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(settings.effectiveDisguiseLabel)
                            .font(ThemePalette.uiFont(14, weight: .bold))
                            .foregroundStyle(fg)
                        Spacer()
                        Circle().fill(cardBg).frame(width: 18, height: 18)
                            .overlay(Image(systemName: "gearshape").font(.system(size: 9)).foregroundStyle(fg.opacity(0.8)))
                    }

                    HStack(spacing: 8) {
                        let swatches: [Color] = switch settings.themeMode {
                        case .light: [Color(hex: "E05A33"), Color.white, Color(hex: "ECF1F7"), Color(hex: "F2F2F7")]
                        case .dark: [Color(hex: "DE5833"), Color(hex: "222228"), Color(hex: "233346"), Color(hex: "2A2A31")]
                        case .oled: [Color(hex: "1B1412"), Color(hex: "121214"), Color(hex: "111A24"), Color(hex: "141417")]
                        }
                        ForEach(Array(swatches.enumerated()), id: \.offset) { _, c in
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(c)
                                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.10), lineWidth: 0.6))
                                .frame(width: 26, height: 26)
                        }
                    }

                    HStack(spacing: 6) {
                        Circle().fill(ThemePalette.online).frame(width: 6, height: 6)
                        Text("42 мс • obfs4")
                            .font(ThemePalette.uiFont(10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(fg)
                        Spacer()
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(cardBg))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(borderCol, lineWidth: 0.7))

                    Spacer()

                    HStack {
                        Spacer()
                        Text(L10n.t("Запрос или .onion", "Search or .onion"))
                            .font(ThemePalette.uiFont(9.5, weight: .medium))
                            .foregroundStyle(secondary)
                        Spacer()
                    }
                    .padding(.vertical, 6)
                    .background(Capsule().fill(cardBg))
                    .overlay(Capsule().strokeBorder(borderCol, lineWidth: 0.7))
                }
                .padding(12)
            }
            .frame(width: 158, height: 214)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(settings.accentPalette.color.opacity(0.45), lineWidth: 1.4))
            .shadow(color: .black.opacity(isLight ? 0.14 : 0.50), radius: 14, y: 8)
            .animation(.spring(response: 0.28, dampingFraction: 0.85), value: settings.themeMode)
            .animation(.spring(response: 0.28, dampingFraction: 0.85), value: settings.wallpaper)
            .animation(.spring(response: 0.28, dampingFraction: 0.85), value: settings.uiFontWeightLevel)
            .animation(.spring(response: 0.28, dampingFraction: 0.85), value: settings.uiFontScale)
            Spacer()
        }
        .padding(.vertical, 8)
    }
}

// MARK: - In-Memory Custom Wallpaper Cache (Eliminates 30fps Disk Decode Jank)

@MainActor
final class WallpaperImageCache: ObservableObject {
    static let shared = WallpaperImageCache()
    @Published private(set) var cachedImage: UIImage?
    private var cachedPath: String = ""
    private var loadingPath: String = ""

    private init() {}

    func image(forPath path: String) -> UIImage? {
        guard !path.isEmpty else {
            cachedImage = nil
            cachedPath = ""
            return nil
        }
        if path == cachedPath, let img = cachedImage {
            return img
        }
        if path != loadingPath {
            loadingPath = path
            DispatchQueue.global(qos: .userInitiated).async {
                let decoded = UIImage(contentsOfFile: path)
                let prepared = decoded?.preparingForDisplay() ?? decoded
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.loadingPath == path else { return }
                    self.cachedPath = path
                    self.cachedImage = prepared
                    self.loadingPath = ""
                }
            }
        }
        return path == cachedPath ? cachedImage : nil
    }
}

// MARK: - Adaptive Device Metrics (iPhone 12 mini -> 17 Pro Max & iPad)

struct DeviceMetrics {
    let width: CGFloat
    let height: CGFloat

    var isCompact: Bool { width <= 378 }
    var isMax: Bool { width >= 425 && width < 700 }
    var isPad: Bool { width >= 700 }

    var horizontalPadding: CGFloat { isPad ? 36 : (isCompact ? 16 : (isMax ? 24 : 20)) }
    var favoriteColumns: Int { isPad ? 6 : 4 }
    var favoriteIconSize: CGFloat { isPad ? 68 : (isCompact ? 58 : (isMax ? 66 : 62)) }
    var favoriteSpacing: CGFloat { isPad ? 24 : (isCompact ? 12 : 16) }
    var bottomBarButtonSize: CGFloat { isCompact ? 46 : 50 }
    var bottomBarCapsuleHeight: CGFloat { isCompact ? 46 : 50 }
    var bottomBarPaddingBottom: CGFloat { isCompact ? 6 : 8 }
    var titleFontSize: CGFloat { isPad ? 38 : (isCompact ? 29 : 33) }
}

// MARK: - Haptics & Motion (Cached Generators for Zero Tap Overhead)

@MainActor
enum Haptics {
    private static let lightGen = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private static let softGen = UIImpactFeedbackGenerator(style: .soft)
    private static let selectGen = UISelectionFeedbackGenerator()
    private static let notifyGen = UINotificationFeedbackGenerator()

    static func light() { guard AppSettings.shared.hapticsEnabled else { return }; lightGen.impactOccurred() }
    static func medium() { guard AppSettings.shared.hapticsEnabled else { return }; mediumGen.impactOccurred() }
    static func soft() { guard AppSettings.shared.hapticsEnabled else { return }; softGen.impactOccurred() }
    static func selection() { guard AppSettings.shared.hapticsEnabled else { return }; selectGen.selectionChanged() }
    static func success() { guard AppSettings.shared.hapticsEnabled else { return }; notifyGen.notificationOccurred(.success) }
    static func warning() { guard AppSettings.shared.hapticsEnabled else { return }; notifyGen.notificationOccurred(.warning) }
    static func error() { guard AppSettings.shared.hapticsEnabled else { return }; notifyGen.notificationOccurred(.error) }
}

enum Motion {
    static func spring(reduced: Bool = false) -> Animation {
        reduced ? .easeOut(duration: 0.14) : .spring(response: 0.34, dampingFraction: 0.82, blendDuration: 0.08)
    }
    static func snappy(reduced: Bool = false) -> Animation {
        reduced ? .easeOut(duration: 0.10) : .spring(response: 0.24, dampingFraction: 0.86)
    }
}

// MARK: - Adaptive Liquid Glass Surface (Light / Dark / OLED, iOS 17–26+)

struct LiquidGlassBackground<S: InsettableShape>: View {
    let shape: S
    let tintOpacity: Double
    let interactive: Bool
    var specularStrength: Double = 1.0

    var body: some View {
        let light = AppSettings.shared.themeMode == .light
        if #available(iOS 26.0, *) {
            let fillColor: Color = light
                ? Color.white.opacity(max(0.32, tintOpacity * 0.65))
                : Color.black.opacity(max(0.28, tintOpacity * 0.62))
            let tintColor: Color = light
                ? Color.white.opacity(interactive ? 0.18 : 0.12)
                : Color.white.opacity(interactive ? 0.05 : 0.04)
            let baseGlass: Glass = interactive ? .regular.tint(tintColor).interactive() : .regular.tint(tintColor)
            shape
                .fill(fillColor)
                .glassEffect(baseGlass, in: shape)
                .overlay { specularBorder(light: light) }
        } else {
            let overlayColor: Color = light
                ? Color.white.opacity(max(0.45, tintOpacity * 0.78))
                : Color(hex: "0A0B0E").opacity(max(0.45, tintOpacity))
            let shadowColor: Color = light ? Color.black.opacity(0.10) : Color.black.opacity(0.55)
            shape
                .fill(.ultraThinMaterial)
                .overlay { shape.fill(overlayColor) }
                .overlay { specularBorder(light: light) }
                .shadow(color: shadowColor, radius: 14, x: 0, y: 7)
        }
    }

    private func specularBorder(light: Bool) -> some View {
        let colors: [Color] = light
            ? [Color.white.opacity(0.85), Color.black.opacity(0.08), Color.white.opacity(0.45)]
            : [Color.white.opacity(0.28 * specularStrength), Color.white.opacity(0.06), Color.white.opacity(0.18 * specularStrength)]
        return shape.strokeBorder(
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
            lineWidth: 0.8
        )
    }
}

// MARK: - Theme-Adaptive Minimalist iOS / Telegram Settings Icon (Light / Dark / OLED)

struct TelegramSquircleIcon: View {
    let symbol: String
    let colors: [Color]
    var size: CGFloat = 30
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        let corner = size * 0.235
        let base = colors.first ?? Color(hex: "0A84FF")
        let palette = adaptiveColors(for: base, mode: settings.themeMode)
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(palette.bg)
            Image(systemName: symbol)
                .font(.system(size: size * 0.50, weight: .medium))
                .foregroundStyle(palette.fg)
            if palette.border != .clear {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 0.6)
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.2), value: settings.themeMode)
    }

    private func adaptiveColors(for base: Color, mode: AppThemeMode) -> (bg: Color, fg: Color, border: Color) {
        let ui = UIColor(base)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        switch mode {
        case .light:
            return (base, .white, .clear)
        case .dark:
            let bg = Color(hue: Double(h), saturation: Double(min(1, s * 0.88)), brightness: Double(max(0.32, min(0.76, b * 0.82))))
            return (bg, Color.white.opacity(0.96), Color.white.opacity(0.08))
        case .oled:
            if s < 0.14 {
                return (Color(hex: "1B1B1F"), Color(hex: "D1D1D6"), Color.white.opacity(0.10))
            }
            let bg = Color(hue: Double(h), saturation: Double(min(0.68, s * 0.72)), brightness: 0.19)
            let fg = Color(hue: Double(h), saturation: Double(min(0.72, s * 0.78)), brightness: 0.98)
            let bdr = fg.opacity(0.18)
            return (bg, fg, bdr)
        }
    }
}

// MARK: - Breathing Onion Shield Glyph

struct OnionShieldGlyph: View {
    var statusColor: Color? = nil
    var size: CGFloat = 22
    var isLight: Bool = false
    var pulsing: Bool = false

    @State private var pulse = false

    var body: some View {
        let fg: Color = isLight ? Color(hex: "1C1C1E") : .white
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                Image(systemName: "shield")
                    .font(.system(size: size, weight: .regular))
                    .foregroundStyle(fg.opacity(0.92))
                Canvas { ctx, canvasSize in
                    let w = canvasSize.width, h = canvasSize.height
                    let cx = w / 2, cy = h * 0.53
                    for scale in [0.92, 0.56] {
                        var path = Path()
                        let rw = w * 0.23 * scale
                        let topY = cy - h * 0.22 * scale
                        let botY = cy + h * 0.19 * scale
                        path.move(to: CGPoint(x: cx, y: topY))
                        path.addCurve(to: CGPoint(x: cx, y: botY), control1: CGPoint(x: cx + rw * 1.4, y: cy - h * 0.04 * scale), control2: CGPoint(x: cx + rw * 1.2, y: botY))
                        path.addCurve(to: CGPoint(x: cx, y: topY), control1: CGPoint(x: cx - rw * 1.2, y: botY), control2: CGPoint(x: cx - rw * 1.4, y: cy - h * 0.04 * scale))
                        ctx.stroke(path, with: .color(fg.opacity(scale > 0.7 ? 0.90 : 0.65)), lineWidth: max(0.85, size * 0.052))
                    }
                }
                .frame(width: size * 0.9, height: size * 0.9)
            }
            if let statusColor {
                ZStack {
                    if pulsing && !AppSettings.shared.reducedMotionOverride {
                        Circle()
                            .fill(statusColor.opacity(0.42))
                            .frame(width: max(10, size * 0.52), height: max(10, size * 0.52))
                            .scaleEffect(pulse ? 1.42 : 0.85)
                            .opacity(pulse ? 0.0 : 0.75)
                            .animation(.easeOut(duration: 1.4).repeatForever(autoreverses: false), value: pulse)
                    }
                    Circle()
                        .fill(statusColor)
                        .frame(width: max(6, size * 0.30), height: max(6, size * 0.30))
                        .overlay(Circle().stroke(isLight ? Color.white : Color.black, lineWidth: 1.2))
                }
                .offset(x: 2, y: 2)
                .onAppear { pulse = pulsing }
                .onChange(of: pulsing) { _, v in pulse = v }
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Theme-Adaptive Minimalist Start Page Icons (Light / Dark / OLED)

struct FavoriteBrandIcon: View {
    let item: FavoriteItem
    let size: CGFloat
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        let mode = settings.themeMode
        let isLight = mode == .light
        let corner = size * 0.23
        let subtleBorder: Color = switch mode {
        case .light: Color.black.opacity(0.07)
        case .dark: Color.white.opacity(0.09)
        case .oled: Color.white.opacity(0.10)
        }
        Group {
            switch item.engineKey {
            case SearchEngine.duckDuckGoOnion.rawValue:
                let tileFill: Color = mode == .oled ? Color(hex: "1B1412") : Color(hex: mode == .light ? "E05A33" : "DE5833")
                let duckColor: Color = mode == .oled ? Color(hex: "FF784E") : .white
                let beakColor: Color = mode == .oled ? Color(hex: "FFD166") : Color(hex: "F6C244")
                let eyeColor: Color = mode == .oled ? Color(hex: "1B1412") : tileFill
                let border: Color = mode == .oled ? Color(hex: "FF784E").opacity(0.20) : .clear
                flatTile(fill: tileFill, corner: corner, border: border) {
                    Canvas { ctx, s in
                        let w = s.width, h = s.height
                        var duck = Path()
                        duck.move(to: CGPoint(x: w * 0.32, y: h * 0.70))
                        duck.addCurve(to: CGPoint(x: w * 0.52, y: h * 0.28), control1: CGPoint(x: w * 0.28, y: h * 0.48), control2: CGPoint(x: w * 0.36, y: h * 0.28))
                        duck.addCurve(to: CGPoint(x: w * 0.65, y: h * 0.43), control1: CGPoint(x: w * 0.62, y: h * 0.28), control2: CGPoint(x: w * 0.66, y: h * 0.36))
                        duck.addCurve(to: CGPoint(x: w * 0.59, y: h * 0.70), control1: CGPoint(x: w * 0.58, y: h * 0.49), control2: CGPoint(x: w * 0.60, y: h * 0.60))
                        duck.closeSubpath()
                        ctx.fill(duck, with: .color(duckColor))
                        var beak = Path()
                        beak.move(to: CGPoint(x: w * 0.60, y: h * 0.40))
                        beak.addLine(to: CGPoint(x: w * 0.77, y: h * 0.43))
                        beak.addCurve(to: CGPoint(x: w * 0.59, y: h * 0.48), control1: CGPoint(x: w * 0.75, y: h * 0.49), control2: CGPoint(x: w * 0.64, y: h * 0.49))
                        beak.closeSubpath()
                        ctx.fill(beak, with: .color(beakColor))
                        ctx.fill(Path(ellipseIn: CGRect(x: w * 0.51, y: h * 0.355, width: w * 0.055, height: w * 0.055)), with: .color(eyeColor))
                    }
                    .frame(width: size, height: size)
                }
            case SearchEngine.torch.rawValue:
                let fill: Color = switch mode { case .light: .white; case .dark: Color(hex: "222228"); case .oled: Color(hex: "121214") }
                let fg: Color = mode == .light ? Color(hex: "1C1C1E") : Color(hex: "F2F2F7")
                flatTile(fill: fill, corner: corner, border: subtleBorder) {
                    Image(systemName: "flame")
                        .font(.system(size: size * 0.43, weight: .regular))
                        .foregroundStyle(fg)
                }
            case SearchEngine.ahmia.rawValue:
                let fill: Color = switch mode { case .light: Color(hex: "ECF1F7"); case .dark: Color(hex: "233346"); case .oled: Color(hex: "111A24") }
                let ring1: Color = switch mode { case .light: Color(hex: "1E3A5F"); case .dark: .white.opacity(0.90); case .oled: Color(hex: "93C5FD") }
                let ring2: Color = switch mode { case .light: Color(hex: "5C7694"); case .dark: .white.opacity(0.50); case .oled: Color(hex: "60A5FA").opacity(0.55) }
                let dot: Color = mode == .light ? Color(hex: "007AFF") : Color(hex: "64D2FF")
                flatTile(fill: fill, corner: corner, border: mode == .oled ? Color(hex: "60A5FA").opacity(0.18) : subtleBorder) {
                    Canvas { ctx, s in
                        let c = CGPoint(x: s.width / 2, y: s.height / 2)
                        let r = min(s.width, s.height) * 0.30
                        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(ring1), lineWidth: max(1.3, size * 0.028))
                        let r2 = r * 0.56
                        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r2, y: c.y - r2, width: r2 * 2, height: r2 * 2)), with: .color(ring2), lineWidth: max(1.1, size * 0.024))
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x + r * 0.58 - 2.6, y: c.y - r * 0.58 - 2.6, width: 5.2, height: 5.2)), with: .color(dot))
                    }
                    .frame(width: size, height: size)
                }
            case SearchEngine.haystak.rawValue:
                let fill: Color = switch mode { case .light: Color(hex: "F2F2F7"); case .dark: Color(hex: "2A2A31"); case .oled: Color(hex: "141417") }
                let fg: Color = mode == .light ? Color(hex: "2C2C2E") : Color(hex: "E5E5EA")
                flatTile(fill: fill, corner: corner, border: subtleBorder) {
                    Image(systemName: "square.stack.3d.up")
                        .font(.system(size: size * 0.41, weight: .regular))
                        .foregroundStyle(fg)
                }
            case SearchEngine.brave.rawValue:
                let fill: Color = switch mode { case .light: Color(hex: "FCECEC"); case .dark: Color(hex: "421F25"); case .oled: Color(hex: "201013") }
                let fg: Color = switch mode { case .light: Color(hex: "9F1D2B"); case .dark: Color(hex: "F5D0D4"); case .oled: Color(hex: "F87171") }
                flatTile(fill: fill, corner: corner, border: mode == .oled ? Color(hex: "F87171").opacity(0.18) : subtleBorder) {
                    Image(systemName: "shield")
                        .font(.system(size: size * 0.42, weight: .regular))
                        .foregroundStyle(fg)
                }
            case SearchEngine.wikipedia.rawValue:
                let fill: Color = switch mode { case .light: .white; case .dark: Color(hex: "38383E"); case .oled: Color(hex: "161618") }
                let fg: Color = mode == .light ? Color(hex: "1C1C1E") : .white
                flatTile(fill: fill, corner: corner, border: subtleBorder) {
                    Text("W")
                        .font(.system(size: size * 0.48, weight: .regular, design: .serif))
                        .foregroundStyle(fg)
                }
            default:
                let base = Color(hex: item.accentHex)
                let fill: Color = mode == .oled ? Color(hex: "18181C") : base
                let fg: Color = mode == .oled ? base : .white
                let bdr: Color = mode == .oled ? base.opacity(0.24) : .clear
                flatTile(fill: fill, corner: corner, border: bdr) {
                    if item.iconSymbol == "globe" {
                        let initial = String(item.title.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
                        Text(initial.isEmpty ? "D" : initial)
                            .font(.system(size: size * 0.44, weight: .semibold, design: .rounded))
                            .foregroundStyle(fg)
                    } else {
                        Image(systemName: item.iconSymbol)
                            .font(.system(size: size * 0.40, weight: .medium))
                            .foregroundStyle(fg)
                    }
                }
            }
        }
        .shadow(color: .black.opacity(isLight ? 0.08 : (mode == .dark ? 0.22 : 0.0)), radius: isLight ? 6 : 4, x: 0, y: 2)
        .animation(.easeOut(duration: 0.2), value: mode)
    }

    private func flatTile<Content: View>(fill: Color, corner: CGFloat, border: Color, @ViewBuilder content: () -> Content) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(fill)
            content()
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(border, lineWidth: 0.6)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Smooth 120 Hz Sparkline

struct LatencySparkline: View {
    let samples: [Double]
    var strokeColor: Color = .white.opacity(0.75)

    var body: some View {
        Canvas { ctx, size in
            let data = samples.count >= 2 ? samples : [48, 52, 46, 55, 42, 44, 41]
            let minVal = max(0, (data.min() ?? 0) * 0.75)
            let maxVal = max(minVal + 10, (data.max() ?? 100) * 1.12)
            let stepX = size.width / CGFloat(max(1, data.count - 1))
            func point(at i: Int) -> CGPoint {
                let norm = (data[i] - minVal) / (maxVal - minVal)
                return CGPoint(x: CGFloat(i) * stepX, y: size.height - CGFloat(norm) * (size.height - 6) - 3)
            }
            var path = Path()
            path.move(to: point(at: 0))
            for idx in 1..<data.count {
                let p = point(at: idx - 1), c = point(at: idx)
                let mid = (p.x + c.x) / 2
                path.addCurve(to: c, control1: CGPoint(x: mid, y: p.y), control2: CGPoint(x: mid, y: c.y))
            }
            var fill = path
            fill.addLine(to: CGPoint(x: size.width, y: size.height))
            fill.addLine(to: CGPoint(x: 0, y: size.height))
            fill.closeSubpath()
            ctx.fill(fill, with: .linearGradient(Gradient(colors: [strokeColor.opacity(0.22), Color.clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            ctx.stroke(path, with: .color(strokeColor), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Parallax Wallpaper Backdrop (Custom Photos + Built-in + Light/Dark/OLED)

struct WallpaperBackdrop: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var parallax = MotionParallaxManager.shared
    @ObservedObject private var wpCache = WallpaperImageCache.shared

    var body: some View {
        let isLight = settings.themeMode == .light
        GeometryReader { proxy in
            ZStack {
                ThemePalette.background(mode: settings.themeMode)
                if settings.wallpaper == .customPhoto,
                   !settings.customWallpaperPath.isEmpty,
                   let uiImg = wpCache.image(forPath: settings.customWallpaperPath) {
                    Image(uiImage: uiImg)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect((settings.gyroParallaxEnabled ? 1.07 : 1.0) + (settings.wallpaperBlur > 0.5 ? 0.06 : 0.0))
                        .blur(radius: settings.wallpaperBlur)
                        .offset(settings.gyroParallaxEnabled ? parallax.offset : .zero)
                        .opacity(settings.wallpaperOpacity)
                        .clipped()
                    Color(isLight ? .white : .black).opacity(isLight ? 0.25 : 0.42)
                } else if settings.wallpaper != .pureBlack {
                    Image(settings.wallpaper.rawValue)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect((settings.gyroParallaxEnabled ? 1.06 : 1.0) + (settings.wallpaperBlur > 0.5 ? 0.06 : 0.0))
                        .blur(radius: settings.wallpaperBlur)
                        .offset(settings.gyroParallaxEnabled ? parallax.offset : .zero)
                        .opacity(settings.wallpaperOpacity)
                        .clipped()
                    LinearGradient(
                        colors: isLight
                            ? [Color.white.opacity(0.25), Color.clear, Color.white.opacity(0.32)]
                            : [Color.black.opacity(0.34), Color.black.opacity(0.16), Color.black.opacity(0.45)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.16), value: parallax.offset)
        .onAppear { parallax.setEnabled(settings.gyroParallaxEnabled) }
        .onChange(of: settings.gyroParallaxEnabled) { _, on in parallax.setEnabled(on) }
    }
}
