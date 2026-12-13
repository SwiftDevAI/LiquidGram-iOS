import SwiftUI

public struct MonetPalette {
    public let preset: MonetSeedPreset
    public let isDark: Bool

    public init(preset: MonetSeedPreset, colorScheme: ColorScheme) {
        self.preset = preset
        self.isDark = (colorScheme == .dark)
    }

    public var primary: Color {
        let h = preset.hue
        return isDark
            ? Color(hue: h, saturation: 0.56, brightness: 0.98)
            : Color(hue: h, saturation: 0.78, brightness: 0.72)
    }

    public var onPrimary: Color {
        isDark
            ? Color(hue: preset.hue, saturation: 0.85, brightness: 0.18)
            : .white
    }

    public var primaryContainer: Color {
        let h = preset.hue
        return isDark
            ? Color(hue: h, saturation: 0.68, brightness: 0.44)
            : Color(hue: h, saturation: 0.22, brightness: 0.96)
    }

    public var onPrimaryContainer: Color {
        let h = preset.hue
        return isDark
            ? Color(hue: h, saturation: 0.22, brightness: 0.98)
            : Color(hue: h, saturation: 0.85, brightness: 0.24)
    }

    public var secondaryContainer: Color {
        let h = fmod(preset.hue + 0.05, 1.0)
        return isDark
            ? Color(hue: h, saturation: 0.42, brightness: 0.30)
            : Color(hue: h, saturation: 0.16, brightness: 0.93)
    }

    public var tertiaryAccent: Color {
        let h = fmod(preset.hue + 0.13, 1.0)
        return isDark
            ? Color(hue: h, saturation: 0.54, brightness: 0.94)
            : Color(hue: h, saturation: 0.75, brightness: 0.65)
    }

    public var surfaceBase: Color {
        let h = preset.hue
        return isDark
            ? Color(hue: h, saturation: 0.24, brightness: 0.08)
            : Color(hue: h, saturation: 0.07, brightness: 0.97)
    }

    public var surfaceContainer: Color {
        let h = preset.hue
        return isDark
            ? Color(hue: h, saturation: 0.24, brightness: 0.15)
            : Color(hue: h, saturation: 0.09, brightness: 0.93)
    }

    public var outgoingBubbleFill: Color {
        let h = preset.hue
        return isDark
            ? Color(hue: h, saturation: 0.68, brightness: 0.48)
            : Color(hue: h, saturation: 0.28, brightness: 0.93)
    }

    public var outgoingBubbleText: Color {
        isDark ? .white : Color(hue: preset.hue, saturation: 0.85, brightness: 0.18)
    }

    public var deletedFill: Color {
        isDark
            ? Color(red: 0.62, green: 0.12, blue: 0.22).opacity(0.78)
            : Color(red: 0.99, green: 0.84, blue: 0.87)
    }

    public var deletedText: Color {
        isDark
            ? Color(red: 1.0, green: 0.86, blue: 0.88)
            : Color(red: 0.58, green: 0.07, blue: 0.16)
    }

    public var editedFill: Color {
        let h = fmod(preset.hue + 0.12, 1.0)
        return isDark
            ? Color(hue: h, saturation: 0.55, brightness: 0.40).opacity(0.80)
            : Color(hue: h, saturation: 0.20, brightness: 0.93)
    }

    public var editedText: Color {
        let h = fmod(preset.hue + 0.12, 1.0)
        return isDark
            ? Color(hue: h, saturation: 0.22, brightness: 0.98)
            : Color(hue: h, saturation: 0.85, brightness: 0.28)
    }
}

/// 12-lobed wavy Material You scalloped circle matching the custom LiquidGram app icon.
public struct WavyScallopShape: Shape {
    public var lobes: Int = 12
    public var amplitude: CGFloat = 0.082

    public init(lobes: Int = 12, amplitude: CGFloat = 0.082) {
        self.lobes = lobes
        self.amplitude = amplitude
    }

    public func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let baseRadius = min(rect.width, rect.height) * 0.5 / (1.0 + amplitude)
        let steps = 240
        var path = Path()

        for i in 0...steps {
            let theta = (Double(i) / Double(steps)) * (.pi * 2.0) - (.pi / 2.0)
            let wave = 1.0 + Double(amplitude) * cos(Double(lobes) * theta)
            let r = Double(baseRadius) * wave
            let pt = CGPoint(
                x: center.x + CGFloat(r * cos(theta)),
                y: center.y + CGFloat(r * sin(theta))
            )
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        path.closeSubpath()
        return path
    }
}

/// Signature 3D refractive Liquid Glass scalloped emblem with Material You paper plane.
public struct LiquidGlassEmblem: View {
    public var size: CGFloat = 104
    public var palette: MonetPalette

    public init(size: CGFloat = 104, palette: MonetPalette) {
        self.size = size
        self.palette = palette
    }

    public var body: some View {
        ZStack {
            WavyScallopShape()
                .fill(.ultraThinMaterial)
                .overlay(
                    WavyScallopShape()
                        .fill(
                            LinearGradient(
                                colors: [
                                    .white.opacity(palette.isDark ? 0.28 : 0.62),
                                    palette.primary.opacity(0.14),
                                    .clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .overlay(
                    WavyScallopShape()
                        .stroke(
                            LinearGradient(
                                colors: [
                                    .white.opacity(0.88),
                                    palette.primary.opacity(0.55),
                                    palette.tertiaryAccent.opacity(0.45),
                                    .white.opacity(0.22)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.8
                        )
                )
                .shadow(color: palette.primary.opacity(0.28), radius: 18, x: 0, y: 10)

            Image(systemName: "paperplane.fill")
                .font(.system(size: size * 0.38, weight: .bold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            palette.isDark ? .white : palette.primary,
                            palette.primary
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .offset(x: -size * 0.02, y: size * 0.01)
                .shadow(color: palette.primary.opacity(0.35), radius: 8, x: 0, y: 4)
        }
        .frame(width: size, height: size)
    }
}

public enum HybridSurfaceRole {
    case liquidChrome
    case materialTonal
    case outgoingBubble
}

/// Bridges Apple's genuine iOS 26 hardware UIGlassEffect (.clear / .regular + _UIFlexInteraction) into SwiftUI.
private struct NativeiOS26GlassBackdrop: UIViewRepresentable {
    let cornerRadius: CGFloat
    let clearStyle: Bool
    let tintColor: UIColor?
    let interactive: Bool

    static var isSupported: Bool {
        NSClassFromString("UIGlassEffect") != nil
    }

    private static func buildGlassEffect(clear: Bool, tint: UIColor?, interactive: Bool) -> UIVisualEffect? {
        guard let cls = NSClassFromString("UIGlassEffect") as? NSObject.Type else { return nil }
        let styleSel = NSSelectorFromString("effectWithStyle:")
        let obj: NSObject
        if cls.responds(to: styleSel) {
            typealias StyleFn = @convention(c) (AnyClass, Selector, Int) -> NSObject?
            let imp = cls.method(for: styleSel)
            let fn = unsafeBitCast(imp, to: StyleFn.self)
            guard let created = fn(cls, styleSel, clear ? 1 : 0) else { return nil }
            obj = created
        } else {
            obj = cls.init()
        }

        let tintSel = NSSelectorFromString("setTintColor:")
        if obj.responds(to: tintSel) {
            obj.perform(tintSel, with: tint)
        }

        let interSel = NSSelectorFromString("setInteractive:")
        if obj.responds(to: interSel) {
            typealias BoolFn = @convention(c) (NSObject, Selector, Bool) -> Void
            let fn = unsafeBitCast(obj.method(for: interSel), to: BoolFn.self)
            fn(obj, interSel, interactive)
        }
        return obj as? UIVisualEffect
    }

    func makeUIView(context: Context) -> UIVisualEffectView {
        let effect = Self.buildGlassEffect(clear: clearStyle, tint: tintColor, interactive: interactive)
        let v = UIVisualEffectView(effect: effect)
        v.backgroundColor = .clear
        v.layer.cornerCurve = .continuous
        v.layer.cornerRadius = cornerRadius
        return v
    }

    func updateUIView(_ uiView: UIVisualEffectView, context: Context) {
        uiView.layer.cornerRadius = cornerRadius
        if let effect = Self.buildGlassEffect(clear: clearStyle, tint: tintColor, interactive: interactive) {
            uiView.effect = effect
        }
    }
}

public struct HybridGlassCardModifier: ViewModifier {
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var colorScheme

    public let role: HybridSurfaceRole
    public let cornerRadius: CGFloat

    public func body(content: Content) -> some View {
        let palette = MonetPalette(preset: settings.seedPreset, colorScheme: colorScheme)
        let rim = settings.specularRimStrength
        let mode = settings.visualMode

        if NativeiOS26GlassBackdrop.isSupported {
            let useClear = (mode != .materialYou) || (role == .liquidChrome)
            let uiTint: UIColor? = {
                switch role {
                case .liquidChrome:
                    return mode == .liquidGlass ? nil : UIColor(palette.primary).withAlphaComponent(0.10 * settings.glassBlurOpacity)
                case .materialTonal:
                    return UIColor(palette.surfaceContainer).withAlphaComponent(0.28 * settings.glassBlurOpacity)
                case .outgoingBubble:
                    return UIColor(palette.primary).withAlphaComponent(mode == .materialYou ? 0.52 : 0.34)
                }
            }()

            content
                .background(
                    NativeiOS26GlassBackdrop(
                        cornerRadius: cornerRadius,
                        clearStyle: useClear,
                        tintColor: uiTint,
                        interactive: true
                    )
                )
        } else {
            let tonalOpacity: Double = {
                switch (role, mode) {
                case (.liquidChrome, .liquidGlass): return 0.08
                case (.liquidChrome, .hybrid5050):  return 0.16
                case (.liquidChrome, .materialYou): return 0.34
                case (.materialTonal, .liquidGlass): return 0.38
                case (.materialTonal, .hybrid5050):  return 0.72
                case (.materialTonal, .materialYou): return 0.90
                case (.outgoingBubble, .liquidGlass): return 0.50
                case (.outgoingBubble, .hybrid5050):  return 0.80
                case (.outgoingBubble, .materialYou): return 0.95
                }
            }()

            let fillTint: Color = {
                switch role {
                case .liquidChrome: return palette.primaryContainer
                case .materialTonal: return palette.surfaceContainer
                case .outgoingBubble: return palette.outgoingBubbleFill
                }
            }()

            content
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .opacity(settings.glassBlurOpacity)

                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(fillTint.opacity(tonalOpacity))

                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        .white.opacity((palette.isDark ? 0.22 : 0.50) * rim),
                                        .clear,
                                        palette.primary.opacity(0.10 * rim)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    .white.opacity((palette.isDark ? 0.52 : 0.82) * rim),
                                    palette.primary.opacity(0.36 * rim),
                                    .white.opacity(0.08 * rim)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.1
                        )
                )
        }
    }
}

public extension View {
    func hybridSurface(_ role: HybridSurfaceRole = .liquidChrome, cornerRadius: CGFloat = 24) -> some View {
        modifier(HybridGlassCardModifier(role: role, cornerRadius: cornerRadius))
    }
}

/// Dynamic ambient Monet + Liquid Glass background canvas.
public struct AmbientLiquidBackground: View {
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var colorScheme

    public init() {}

    public var body: some View {
        let palette = MonetPalette(preset: settings.seedPreset, colorScheme: colorScheme)
        ZStack {
            palette.surfaceBase.ignoresSafeArea()

            Circle()
                .fill(palette.primary.opacity(palette.isDark ? 0.24 : 0.18))
                .frame(width: 320, height: 320)
                .blur(radius: 75)
                .offset(x: -110, y: -220)

            Circle()
                .fill(palette.tertiaryAccent.opacity(palette.isDark ? 0.20 : 0.15))
                .frame(width: 290, height: 290)
                .blur(radius: 80)
                .offset(x: 130, y: 210)
        }
        .ignoresSafeArea()
    }
}
