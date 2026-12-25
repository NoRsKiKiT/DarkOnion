import SwiftUI
import UIKit

// MARK: - Color Hex Helper

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        case 3:
            (r, g, b) = (((int >> 8) & 0xF) * 17, ((int >> 4) & 0xF) * 17, (int & 0xF) * 17)
        default:
            (r, g, b) = (255, 255, 255)
        }
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: 1)
    }
}

// MARK: - OLED & Titanium Theme Tokens

enum ThemePalette {
    static func background(pureOLED: Bool) -> Color {
        pureOLED ? Color.black : Color(hex: "09090C")
    }

    static func surface(pureOLED: Bool) -> Color {
        pureOLED ? Color(hex: "0E0E12") : Color(hex: "141419")
    }

    static func surfaceElevated(pureOLED: Bool) -> Color {
        pureOLED ? Color(hex: "16161C") : Color(hex: "1C1C23")
    }

    static func hairline() -> Color {
        Color.white.opacity(0.11)
    }

    static func primaryText(highContrast: Bool) -> Color {
        highContrast ? Color.white : Color(hex: "F3F4F6")
    }

    static func secondaryText(highContrast: Bool) -> Color {
        highContrast ? Color(hex: "B8BCC8") : Color(hex: "8E929E")
    }

    static let online = Color(hex: "34D399")
    static let warning = Color(hex: "FBBF24")
    static let danger = Color(hex: "F87171")
}

// MARK: - Adaptive Device Metrics (iPhone 12 mini -> 17 Pro Max & iPad)

struct DeviceMetrics {
    let width: CGFloat
    let height: CGFloat

    var isCompact: Bool { width <= 378 }        // iPhone 12 mini / 13 mini / SE
    var isMax: Bool { width >= 425 && width < 700 } // Plus / Air / Pro Max (12–17)
    var isPad: Bool { width >= 700 }

    var horizontalPadding: CGFloat {
        if isPad { return 36 }
        if isCompact { return 16 }
        if isMax { return 24 }
        return 20
    }

    var favoriteColumns: Int {
        if isPad { return 6 }
        return 4
    }

    var favoriteIconSize: CGFloat {
        if isPad { return 68 }
        if isCompact { return 58 }
        if isMax { return 66 }
        return 62
    }

    var favoriteSpacing: CGFloat {
        if isPad { return 24 }
        if isCompact { return 12 }
        return 16
    }

    var bottomBarButtonSize: CGFloat {
        isCompact ? 46 : 50
    }

    var bottomBarCapsuleHeight: CGFloat {
        isCompact ? 46 : 50
    }

    var bottomBarPaddingBottom: CGFloat {
        isCompact ? 6 : 8
    }

    var titleFontSize: CGFloat {
        if isPad { return 38 }
        if isCompact { return 29 }
        return 33
    }
}

// MARK: - Haptics Helper

@MainActor
enum Haptics {
    static func light() {
        guard AppSettings.shared.hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func medium() {
        guard AppSettings.shared.hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func soft() {
        guard AppSettings.shared.hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    static func selection() {
        guard AppSettings.shared.hapticsEnabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func success() {
        guard AppSettings.shared.hapticsEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        guard AppSettings.shared.hapticsEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    static func error() {
        guard AppSettings.shared.hapticsEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

// MARK: - Motion Helper

enum Motion {
    static func spring(reduced: Bool = false) -> Animation {
        reduced ? .easeOut(duration: 0.14) : .spring(response: 0.34, dampingFraction: 0.82, blendDuration: 0.08)
    }

    static func snappy(reduced: Bool = false) -> Animation {
        reduced ? .easeOut(duration: 0.10) : .spring(response: 0.24, dampingFraction: 0.86)
    }
}

// MARK: - Smoked-Titanium Liquid Glass Surface (iOS 17–26+)

struct LiquidGlassBackground<S: InsettableShape>: View {
    let shape: S
    let tintOpacity: Double
    let interactive: Bool
    var specularStrength: Double = 1.0

    var body: some View {
        if #available(iOS 26.0, *) {
            // Native Liquid Glass on iOS 26+ while keeping dark OLED smoked-titanium tint
            shape
                .fill(Color.black.opacity(max(0.28, tintOpacity * 0.62)))
                .glassEffect(
                    interactive ? .regular.tint(Color.white.opacity(0.05)).interactive() : .regular.tint(Color.white.opacity(0.04)),
                    in: shape
                )
                .overlay {
                    specularBorder
                }
        } else {
            shape
                .fill(.ultraThinMaterial)
                .overlay {
                    shape.fill(Color(hex: "0A0B0E").opacity(max(0.45, tintOpacity)))
                }
                .overlay {
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.11 * specularStrength),
                                Color.white.opacity(0.02 * specularStrength),
                                Color.clear,
                                Color.white.opacity(0.04 * specularStrength)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
                .overlay {
                    specularBorder
                }
                .shadow(color: .black.opacity(0.55), radius: 16, x: 0, y: 8)
        }
    }

    private var specularBorder: some View {
        shape
            .strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.28 * specularStrength),
                        Color.white.opacity(0.07 * specularStrength),
                        Color.white.opacity(0.03 * specularStrength),
                        Color.white.opacity(0.18 * specularStrength)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.8
            )
    }
}

// MARK: - Telegram-Style Glossy Squircle Icon (Settings & Controls)

struct TelegramSquircleIcon: View {
    let symbol: String
    let colors: [Color]
    var size: CGFloat = 31

    var body: some View {
        let corner = size * 0.255
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: colors,
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.26), Color.clear],
                        startPoint: .top,
                        endPoint: .center
                    )
                )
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

// MARK: - Bespoke DarkOnion Onion Shield Symbol

struct OnionShieldGlyph: View {
    var statusColor: Color? = nil
    var size: CGFloat = 22

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                Image(systemName: "shield.fill")
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.white.opacity(0.22), Color.white.opacity(0.08)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                Image(systemName: "shield")
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                // Concentric minimalist onion rings drawn crisply in SwiftUI
                Canvas { ctx, canvasSize in
                    let w = canvasSize.width
                    let h = canvasSize.height
                    let cx = w / 2
                    let cy = h * 0.53
                    for scale in [0.95, 0.62, 0.30] {
                        var path = Path()
                        let rw = w * 0.24 * scale
                        let topY = cy - h * 0.24 * scale
                        let botY = cy + h * 0.20 * scale
                        path.move(to: CGPoint(x: cx, y: topY))
                        path.addCurve(
                            to: CGPoint(x: cx, y: botY),
                            control1: CGPoint(x: cx + rw * 1.45, y: cy - h * 0.04 * scale),
                            control2: CGPoint(x: cx + rw * 1.25, y: botY)
                        )
                        path.addCurve(
                            to: CGPoint(x: cx, y: topY),
                            control1: CGPoint(x: cx - rw * 1.25, y: botY),
                            control2: CGPoint(x: cx - rw * 1.45, y: cy - h * 0.04 * scale)
                        )
                        ctx.stroke(path, with: .color(.white.opacity(scale > 0.5 ? 0.92 : 0.72)), lineWidth: max(0.8, size * 0.055))
                    }
                }
                .frame(width: size * 0.9, height: size * 0.9)
            }
            if let statusColor {
                Circle()
                    .fill(statusColor)
                    .frame(width: max(6, size * 0.32), height: max(6, size * 0.32))
                    .overlay(Circle().stroke(Color.black.opacity(0.85), lineWidth: 1.2))
                    .shadow(color: statusColor.opacity(0.75), radius: 3)
                    .offset(x: 2, y: 2)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Search Engine & Favorite Squircle Brand Icons

struct FavoriteBrandIcon: View {
    let item: FavoriteItem
    let size: CGFloat

    var body: some View {
        let corner = size * 0.245
        Group {
            switch item.engineKey {
            case SearchEngine.duckDuckGoOnion.rawValue:
                Image("IconDuckDuckGo")
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                    .overlay(glossOverlay(corner: corner, intensity: 0.14))

            case SearchEngine.torch.rawValue:
                squircleBase(colors: [Color(hex: "2B2B31"), Color(hex: "0D0D10")], corner: corner) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: size * 0.50, weight: .semibold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color(hex: "F3EAD8"), Color(hex: "A89E8B")],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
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
                        let dot = CGRect(x: c.x + r * 0.36 - 3, y: c.y - r * 0.42 - 3, width: 6, height: 6)
                        ctx.fill(Path(ellipseIn: dot), with: .color(.white))
                    }
                    .frame(width: size, height: size)
                }

            case SearchEngine.haystak.rawValue:
                squircleBase(colors: [Color(hex: "2A2D34"), Color(hex: "121418")], corner: corner) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: size * 0.44, weight: .medium))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.white.opacity(0.96), Color(hex: "9CA3AF")],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(alignment: .center) {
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
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color(hex: "FFFFFF"), Color(hex: "E5B5BA")],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }

            case SearchEngine.wikipedia.rawValue:
                squircleBase(colors: [Color(hex: "7B7F87"), Color(hex: "3B3E44")], corner: corner) {
                    Text("W")
                        .font(.system(size: size * 0.54, weight: .medium, design: .serif))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.white, Color(hex: "E5E7EB")],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }

            default:
                let baseColor = Color(hex: item.accentHex)
                squircleBase(colors: [baseColor.opacity(0.92), baseColor.opacity(0.45)], corner: corner) {
                    if item.iconSymbol == "globe" {
                        let initial = String(item.title.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
                        Text(initial.isEmpty ? "D" : initial)
                            .font(.system(size: size * 0.46, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    } else {
                        Image(systemName: item.iconSymbol)
                            .font(.system(size: size * 0.44, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .shadow(color: .black.opacity(0.42), radius: 10, x: 0, y: 6)
    }

    private func squircleBase<Content: View>(colors: [Color], corner: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            content()
            glossOverlay(corner: corner, intensity: 0.20)
        }
        .frame(width: size, height: size)
    }

    private func glossOverlay(corner: CGFloat, intensity: Double) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(intensity), Color.clear, Color.black.opacity(0.18)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.28), Color.white.opacity(0.06), Color.white.opacity(0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.7
                )
        }
    }
}

// MARK: - Smooth 120 Hz Latency Sparkline

struct LatencySparkline: View {
    let samples: [Double]
    var strokeColor: Color = .white.opacity(0.75)

    var body: some View {
        Canvas { ctx, size in
            let data = samples.count >= 2 ? samples : [48, 52, 46, 55, 42, 44, 41]
            let minVal = max(0, (data.min() ?? 0) * 0.75)
            let maxVal = max(minVal + 10, (data.max() ?? 100) * 1.12)
            let stepX = size.width / CGFloat(max(1, data.count - 1))

            func point(at index: Int) -> CGPoint {
                let norm = (data[index] - minVal) / (maxVal - minVal)
                let y = size.height - CGFloat(norm) * (size.height - 6) - 3
                return CGPoint(x: CGFloat(index) * stepX, y: y)
            }

            var path = Path()
            let first = point(at: 0)
            path.move(to: first)
            for idx in 1..<data.count {
                let prev = point(at: idx - 1)
                let curr = point(at: idx)
                let midX = (prev.x + curr.x) / 2
                path.addCurve(to: curr, control1: CGPoint(x: midX, y: prev.y), control2: CGPoint(x: midX, y: curr.y))
            }

            var fill = path
            fill.addLine(to: CGPoint(x: size.width, y: size.height))
            fill.addLine(to: CGPoint(x: 0, y: size.height))
            fill.closeSubpath()

            ctx.fill(
                fill,
                with: .linearGradient(
                    Gradient(colors: [strokeColor.opacity(0.22), Color.clear]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            ctx.stroke(path, with: .color(strokeColor), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - OLED Wallpaper Layer

struct WallpaperBackdrop: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        ZStack {
            ThemePalette.background(pureOLED: settings.pureOLEDBlack)
                .ignoresSafeArea()
            if settings.wallpaper != .pureBlack {
                Image(settings.wallpaper.rawValue)
                    .resizable()
                    .scaledToFill()
                    .opacity(settings.wallpaperOpacity)
                    .ignoresSafeArea()
                // Subtle vignette preserves crisp text readability everywhere
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.35),
                        Color.black.opacity(0.18),
                        Color.black.opacity(0.45)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            }
        }
    }
}
