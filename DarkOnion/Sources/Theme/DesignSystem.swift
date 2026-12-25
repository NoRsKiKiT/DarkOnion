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

// MARK: - Haptics & Motion

@MainActor
enum Haptics {
    static func light() { guard AppSettings.shared.hapticsEnabled else { return }; UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func medium() { guard AppSettings.shared.hapticsEnabled else { return }; UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func soft() { guard AppSettings.shared.hapticsEnabled else { return }; UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    static func selection() { guard AppSettings.shared.hapticsEnabled else { return }; UISelectionFeedbackGenerator().selectionChanged() }
    static func success() { guard AppSettings.shared.hapticsEnabled else { return }; UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { guard AppSettings.shared.hapticsEnabled else { return }; UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    static func error() { guard AppSettings.shared.hapticsEnabled else { return }; UINotificationFeedbackGenerator().notificationOccurred(.error) }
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

// MARK: - Telegram Squircle Icon

struct TelegramSquircleIcon: View {
    let symbol: String
    let colors: [Color]
    var size: CGFloat = 31

    var body: some View {
        let corner = size * 0.255
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(LinearGradient(colors: [Color.white.opacity(0.26), Color.clear], startPoint: .top, endPoint: .center))
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
            Image(systemName: symbol)
                .font(.system(size: size * 0.50, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.22), radius: 1, y: 0.5)
        }
        .frame(width: size, height: size)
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
                Image(systemName: "shield.fill")
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(fg.opacity(0.14))
                Image(systemName: "shield")
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(fg.opacity(0.92))
                Canvas { ctx, canvasSize in
                    let w = canvasSize.width, h = canvasSize.height
                    let cx = w / 2, cy = h * 0.53
                    for scale in [0.95, 0.62, 0.30] {
                        var path = Path()
                        let rw = w * 0.24 * scale
                        let topY = cy - h * 0.24 * scale
                        let botY = cy + h * 0.20 * scale
                        path.move(to: CGPoint(x: cx, y: topY))
                        path.addCurve(to: CGPoint(x: cx, y: botY), control1: CGPoint(x: cx + rw * 1.45, y: cy - h * 0.04 * scale), control2: CGPoint(x: cx + rw * 1.25, y: botY))
                        path.addCurve(to: CGPoint(x: cx, y: topY), control1: CGPoint(x: cx - rw * 1.25, y: botY), control2: CGPoint(x: cx - rw * 1.45, y: cy - h * 0.04 * scale))
                        ctx.stroke(path, with: .color(fg.opacity(scale > 0.5 ? 0.92 : 0.72)), lineWidth: max(0.8, size * 0.055))
                    }
                }
                .frame(width: size * 0.9, height: size * 0.9)
            }
            if let statusColor {
                ZStack {
                    if pulsing {
                        Circle()
                            .fill(statusColor.opacity(0.45))
                            .frame(width: max(10, size * 0.52), height: max(10, size * 0.52))
                            .scaleEffect(pulse ? 1.45 : 0.85)
                            .opacity(pulse ? 0.0 : 0.8)
                            .animation(.easeOut(duration: 1.4).repeatForever(autoreverses: false), value: pulse)
                    }
                    Circle()
                        .fill(statusColor)
                        .frame(width: max(6, size * 0.32), height: max(6, size * 0.32))
                        .overlay(Circle().stroke(isLight ? Color.white : Color.black.opacity(0.85), lineWidth: 1.2))
                        .shadow(color: statusColor.opacity(0.75), radius: 3)
                }
                .offset(x: 2, y: 2)
                .onAppear { pulse = pulsing }
                .onChange(of: pulsing) { _, v in pulse = v }
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Search Engine Brand Icons

struct FavoriteBrandIcon: View {
    let item: FavoriteItem
    let size: CGFloat

    var body: some View {
        let corner = size * 0.245
        Group {
            switch item.engineKey {
            case SearchEngine.duckDuckGoOnion.rawValue:
                Image("IconDuckDuckGo").resizable().scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                    .overlay(glossOverlay(corner: corner, intensity: 0.14))
            case SearchEngine.torch.rawValue:
                squircleBase(colors: [Color(hex: "2B2B31"), Color(hex: "0D0D10")], corner: corner) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: size * 0.50, weight: .semibold))
                        .foregroundStyle(LinearGradient(colors: [Color(hex: "F3EAD8"), Color(hex: "A89E8B")], startPoint: .top, endPoint: .bottom))
                }
            case SearchEngine.ahmia.rawValue:
                squircleBase(colors: [Color(hex: "3D546D"), Color(hex: "1B2736")], corner: corner) {
                    Canvas { ctx, s in
                        let c = CGPoint(x: s.width / 2, y: s.height / 2)
                        let r = min(s.width, s.height) * 0.36
                        for f in [1.0, 0.68, 0.38] {
                            let rect = CGRect(x: c.x - r * f, y: c.y - r * f, width: r * 2 * f, height: r * 2 * f)
                            ctx.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(f == 1 ? 0.90 : 0.62)), lineWidth: size * 0.032)
                        }
                        var sweep = Path()
                        sweep.move(to: c)
                        sweep.addArc(center: c, radius: r, startAngle: .degrees(-78), endAngle: .degrees(-24), clockwise: false)
                        sweep.closeSubpath()
                        ctx.fill(sweep, with: .color(.white.opacity(0.32)))
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x + r * 0.36 - 3, y: c.y - r * 0.42 - 3, width: 6, height: 6)), with: .color(.white))
                    }
                    .frame(width: size, height: size)
                }
            case SearchEngine.haystak.rawValue:
                squircleBase(colors: [Color(hex: "2A2D34"), Color(hex: "121418")], corner: corner) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: size * 0.44, weight: .medium))
                        .foregroundStyle(LinearGradient(colors: [.white.opacity(0.96), Color(hex: "9CA3AF")], startPoint: .top, endPoint: .bottom))
                        .overlay {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: size * 0.21, weight: .bold))
                                .foregroundStyle(Color(hex: "121418"))
                                .offset(y: -size * 0.09)
                        }
                }
            case SearchEngine.brave.rawValue:
                squircleBase(colors: [Color(hex: "57242A"), Color(hex: "261013")], corner: corner) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: size * 0.48, weight: .semibold))
                        .foregroundStyle(LinearGradient(colors: [.white, Color(hex: "E5B5BA")], startPoint: .top, endPoint: .bottom))
                }
            case SearchEngine.wikipedia.rawValue:
                squircleBase(colors: [Color(hex: "7B7F87"), Color(hex: "3B3E44")], corner: corner) {
                    Text("W").font(.system(size: size * 0.54, weight: .medium, design: .serif)).foregroundStyle(.white)
                }
            default:
                let baseColor = Color(hex: item.accentHex)
                squircleBase(colors: [baseColor.opacity(0.92), baseColor.opacity(0.45)], corner: corner) {
                    if item.iconSymbol == "globe" {
                        let initial = String(item.title.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
                        Text(initial.isEmpty ? "D" : initial).font(.system(size: size * 0.46, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    } else {
                        Image(systemName: item.iconSymbol).font(.system(size: size * 0.44, weight: .semibold)).foregroundStyle(.white)
                    }
                }
            }
        }
        .shadow(color: .black.opacity(AppSettings.shared.themeMode == .light ? 0.16 : 0.42), radius: 10, x: 0, y: 6)
    }

    private func squircleBase<Content: View>(colors: [Color], corner: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous).fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            content()
            glossOverlay(corner: corner, intensity: 0.20)
        }
        .frame(width: size, height: size)
    }

    private func glossOverlay(corner: CGFloat, intensity: Double) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(LinearGradient(colors: [Color.white.opacity(intensity), Color.clear, Color.black.opacity(0.18)], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.06), Color.white.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.7)
        }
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

    var body: some View {
        let isLight = settings.themeMode == .light
        ZStack {
            ThemePalette.background(mode: settings.themeMode).ignoresSafeArea()
            if settings.wallpaper == .customPhoto,
               !settings.customWallpaperPath.isEmpty,
               let uiImg = UIImage(contentsOfFile: settings.customWallpaperPath) {
                Image(uiImage: uiImg)
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(settings.gyroParallaxEnabled ? 1.07 : 1.0)
                    .offset(settings.gyroParallaxEnabled ? parallax.offset : .zero)
                    .opacity(settings.wallpaperOpacity)
                    .ignoresSafeArea()
                Color(isLight ? .white : .black).opacity(isLight ? 0.25 : 0.42).ignoresSafeArea()
            } else if settings.wallpaper != .pureBlack {
                Image(settings.wallpaper.rawValue)
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(settings.gyroParallaxEnabled ? 1.06 : 1.0)
                    .offset(settings.gyroParallaxEnabled ? parallax.offset : .zero)
                    .opacity(settings.wallpaperOpacity)
                    .ignoresSafeArea()
                LinearGradient(
                    colors: isLight
                        ? [Color.white.opacity(0.25), Color.clear, Color.white.opacity(0.32)]
                        : [Color.black.opacity(0.34), Color.black.opacity(0.16), Color.black.opacity(0.45)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            }
        }
        .animation(.easeOut(duration: 0.16), value: parallax.offset)
        .onAppear { parallax.setEnabled(settings.gyroParallaxEnabled) }
        .onChange(of: settings.gyroParallaxEnabled) { _, on in parallax.setEnabled(on) }
    }
}
