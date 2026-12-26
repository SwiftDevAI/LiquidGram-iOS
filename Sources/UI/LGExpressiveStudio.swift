import SwiftUI
import UIKit
import ExpressiveUI

// MARK: - Native UIKit UIGlassEffect Surface Representable (Zero layer.mask!)

private struct LGNativeGlassSurface: UIViewRepresentable {
    var topLeft: CGFloat
    var topRight: CGFloat
    var bottomRight: CGFloat
    var bottomLeft: CGFloat
    var interactive: Bool = false
    var glassTint: UIColor? = nil
    var outlineColor: UIColor? = nil

    func makeUIView(context: Context) -> LGLiquidGlassView {
        let maxR = max(max(topLeft, topRight), max(bottomRight, bottomLeft))
        let v = LGLiquidGlassView(role: .liquidChrome, cornerRadius: maxR, interactive: interactive)
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ uiView: LGLiquidGlassView, context: Context) {
        uiView.role = .liquidChrome
        uiView.allowsInteractiveFlex = interactive
        uiView.customGlassTint = glassTint
        uiView.customOutlineColor = outlineColor
        uiView.setCornerRadiiTopLeft(topLeft, topRight: topRight, bottomRight: bottomRight, bottomLeft: bottomLeft)
        uiView.refreshAppearance()
    }
}

// MARK: - Authentic System iOS 27 UIKit UISwitch & UISlider (100% Native Liquid Glass Controls)

private struct LGSystemUISwitch: UIViewRepresentable {
    @Binding var isOn: Bool
    var onTint: UIColor? = nil

    final class Coordinator: NSObject {
        var parent: LGSystemUISwitch
        init(_ parent: LGSystemUISwitch) {
            self.parent = parent
        }
        @objc func valueChanged(_ sender: UISwitch) {
            if parent.isOn != sender.isOn {
                parent.isOn = sender.isOn
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UISwitch {
        let sw = UISwitch()
        sw.clipsToBounds = false
        sw.setContentHuggingPriority(.required, for: .horizontal)
        sw.setContentHuggingPriority(.required, for: .vertical)
        sw.setContentCompressionResistancePriority(.required, for: .horizontal)
        sw.setContentCompressionResistancePriority(.required, for: .vertical)
        // Keep thumbTintColor == nil so iOS 27 renders the authentic Liquid Glass crystal lens thumb!
        if let onTint {
            sw.onTintColor = onTint
        }
        sw.isOn = isOn
        sw.addTarget(context.coordinator, action: #selector(Coordinator.valueChanged(_:)), for: .valueChanged)
        return sw
    }

    func updateUIView(_ uiView: UISwitch, context: Context) {
        context.coordinator.parent = self
        if uiView.onTintColor != onTint {
            uiView.onTintColor = onTint
        }
        if uiView.isOn != isOn {
            uiView.setOn(isOn, animated: true)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISwitch, context: Context) -> CGSize? {
        uiView.intrinsicContentSize
    }
}

private struct LGSystemUISlider: UIViewRepresentable {
    @Binding var value: Double
    let bounds: ClosedRange<Double>
    var step: Double? = nil

    final class Coordinator: NSObject {
        var parent: LGSystemUISlider
        init(_ parent: LGSystemUISlider) {
            self.parent = parent
        }

        @objc func valueChanged(_ sender: UISlider) {
            var next = Double(sender.value)
            if let step = parent.step, step > 0 {
                let steps = round((next - parent.bounds.lowerBound) / step)
                next = min(parent.bounds.upperBound, max(parent.bounds.lowerBound, parent.bounds.lowerBound + steps * step))
                if abs(Double(sender.value) - next) > 0.0001 {
                    sender.setValue(Float(next), animated: false)
                }
            }
            if abs(next - parent.value) > 0.0005 {
                let crossedStep = (parent.step != nil) && (abs(next - parent.value) >= (parent.step! * 0.5))
                parent.value = next
                if crossedStep {
                    UISelectionFeedbackGenerator().selectionChanged()
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider()
        slider.clipsToBounds = false
        slider.isContinuous = true
        slider.minimumValue = Float(bounds.lowerBound)
        slider.maximumValue = Float(bounds.upperBound)
        slider.value = Float(min(max(value, bounds.lowerBound), bounds.upperBound))
        // IMPORTANT: Keep thumbTintColor == nil and thumbImage == nil so iOS 27 renders
        // the 100% authentic system magnifying Liquid Glass capsule thumb!
        slider.addTarget(context.coordinator, action: #selector(Coordinator.valueChanged(_:)), for: .valueChanged)
        return slider
    }

    func updateUIView(_ uiView: UISlider, context: Context) {
        context.coordinator.parent = self
        if abs(Double(uiView.minimumValue) - bounds.lowerBound) > 0.0001 {
            uiView.minimumValue = Float(bounds.lowerBound)
        }
        if abs(Double(uiView.maximumValue) - bounds.upperBound) > 0.0001 {
            uiView.maximumValue = Float(bounds.upperBound)
        }
        if !uiView.isTracking && abs(Double(uiView.value) - value) > 0.0005 {
            uiView.setValue(Float(min(max(value, bounds.lowerBound), bounds.upperBound)), animated: false)
        }
    }
}

private struct LGSystemUISliderRow: View {
    @Binding var value: Double
    let bounds: ClosedRange<Double>
    var step: Double? = nil
    var isDark: Bool

    var body: some View {
        ZStack {
            // Subtle iOS 27 system tick dots along the track when stepped (matching system reference)
            if let step, step > 0 {
                GeometryReader { proxy in
                    let count = Int(round((bounds.upperBound - bounds.lowerBound) / step))
                    if count > 1 && count <= 24 {
                        let pad: CGFloat = 16
                        let usableW = max(1, proxy.size.width - pad * 2)
                        let span = max(0.0001, bounds.upperBound - bounds.lowerBound)
                        let frac = CGFloat((value - bounds.lowerBound) / span)
                        ForEach(0...count, id: \.self) { idx in
                            let f = CGFloat(idx) / CGFloat(count)
                            Circle()
                                .fill(
                                    f <= frac + 0.001
                                        ? Color.white.opacity(0.65)
                                        : Color.primary.opacity(isDark ? 0.28 : 0.20)
                                )
                                .frame(width: 4, height: 4)
                                .position(x: pad + usableW * f, y: proxy.size.height * 0.5)
                        }
                    }
                }
                .allowsHitTesting(false)
            }

            LGSystemUISlider(value: $value, bounds: bounds, step: step)
        }
        .frame(height: 38)
    }
}

// MARK: - Hybrid M3-Shaped Liquid Glass Switch (M3 Geometry + UIGlassEffect Material)

private struct LGLiquidGlassToggleRow<LabelContent: View>: View {
    @Binding var isOn: Bool
    var accentColor: Color
    var accentUIColor: UIColor
    var isDark: Bool
    var useM3Shape: Bool = false
    @ViewBuilder var label: () -> LabelContent

    @State private var isPressed: Bool = false

    private var trackWidth: CGFloat { useM3Shape ? 54 : 58 }
    private var trackHeight: CGFloat { 32 }

    var body: some View {
        HStack(spacing: 12) {
            label()
            Spacer(minLength: 0)
            glassSwitchControl
        }
    }

    private var glassSwitchControl: some View {
        let restThumbW: CGFloat = useM3Shape ? (isOn ? 24 : 18) : 29
        let restThumbH: CGFloat = useM3Shape ? (isOn ? 24 : 18) : 24
        let activeThumbW: CGFloat = isPressed ? (useM3Shape ? 30 : 37) : restThumbW
        let activeThumbH: CGFloat = isPressed ? (useM3Shape ? 28 : 28) : restThumbH
        let thumbRadius: CGFloat = (useM3Shape && isPressed) ? 9 : (activeThumbH * 0.5)

        let travelInset: CGFloat = 3.5
        let offsetX: CGFloat = isOn
            ? (trackWidth - activeThumbW - travelInset)
            : travelInset

        return ZStack(alignment: .leading) {
            // Translucent Liquid Glass Track
            LGNativeGlassSurface(
                topLeft: trackHeight * 0.5,
                topRight: trackHeight * 0.5,
                bottomRight: trackHeight * 0.5,
                bottomLeft: trackHeight * 0.5,
                interactive: false,
                glassTint: isOn
                    ? accentUIColor.withAlphaComponent(isDark ? 0.52 : 0.46)
                    : UIColor(white: isDark ? 0.85 : 0.35, alpha: 0.12),
                outlineColor: isOn
                    ? accentUIColor.withAlphaComponent(0.75)
                    : UIColor(white: 1.0, alpha: isDark ? 0.28 : 0.55)
            )
            .background(
                Capsule(style: .continuous)
                    .fill(isOn ? accentColor.opacity(isDark ? 0.38 : 0.30) : Color.primary.opacity(0.06))
            )

            // Refractive Crystal UIGlassEffect Droplet Thumb
            ZStack {
                LGNativeGlassSurface(
                    topLeft: thumbRadius,
                    topRight: thumbRadius,
                    bottomRight: thumbRadius,
                    bottomLeft: thumbRadius,
                    interactive: true,
                    glassTint: isPressed
                        ? UIColor(white: 1.0, alpha: 0.08)
                        : UIColor(white: 1.0, alpha: isDark ? 0.22 : 0.52),
                    outlineColor: UIColor(white: 1.0, alpha: isPressed ? 0.85 : 0.65)
                )
                .shadow(color: .black.opacity(isPressed ? 0.26 : 0.16), radius: isPressed ? 6 : 3, x: 0, y: 2)

                if useM3Shape && isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .black))
                        .foregroundStyle(isDark ? .white : accentColor)
                }
            }
            .frame(width: activeThumbW, height: activeThumbH)
            .offset(x: max(2, min(trackWidth - activeThumbW - 2, offsetX)))
        }
        .frame(width: trackWidth, height: trackHeight)
        .contentShape(Rectangle())
        .animation(.spring(response: 0.26, dampingFraction: 0.68), value: isOn)
        .animation(.spring(response: 0.22, dampingFraction: 0.62), value: isPressed)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if !isPressed {
                        isPressed = true
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    if abs(drag.translation.width) > 10 {
                        let targetOn = drag.location.x > (trackWidth * 0.5)
                        if targetOn != isOn {
                            isOn = targetOn
                            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                        }
                    }
                }
                .onEnded { drag in
                    isPressed = false
                    if abs(drag.translation.width) <= 10 {
                        isOn.toggle()
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                }
        )
    }
}

// MARK: - iOS 27 Liquid Glass Slider (Refractive UIGlassEffect Droplet Lens Thumb)

private struct LGLiquidGlassSlider: View {
    @Binding var value: Double
    let bounds: ClosedRange<Double>
    var step: Double? = nil
    var accentColor: Color
    var accentUIColor: UIColor
    var isDark: Bool
    var useM3Shape: Bool = false

    @State private var isDragging: Bool = false

    private var fraction: CGFloat {
        let span = bounds.upperBound - bounds.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat(min(max((value - bounds.lowerBound) / span, 0), 1))
    }

    var body: some View {
        GeometryReader { proxy in
            let totalW = max(40, proxy.size.width)
            let trackH: CGFloat = useM3Shape ? 16 : 9
            let restThumbW: CGFloat = useM3Shape ? 8 : 32
            let restThumbH: CGFloat = useM3Shape ? 38 : 22
            let thumbW: CGFloat = isDragging ? (useM3Shape ? 14 : 42) : restThumbW
            let thumbH: CGFloat = isDragging ? (useM3Shape ? 42 : 29) : restThumbH
            let thumbRadius: CGFloat = useM3Shape ? (isDragging ? 5 : 4) : (thumbH * 0.5)

            let usableW = max(1, totalW - restThumbW)
            let centerX = restThumbW * 0.5 + usableW * fraction
            let fillW = max(trackH, min(totalW, centerX))

            ZStack(alignment: .leading) {
                // Translucent Glass Track
                LGNativeGlassSurface(
                    topLeft: trackH * 0.5,
                    topRight: trackH * 0.5,
                    bottomRight: trackH * 0.5,
                    bottomLeft: trackH * 0.5,
                    interactive: false,
                    glassTint: UIColor(white: isDark ? 0.85 : 0.30, alpha: 0.12),
                    outlineColor: UIColor(white: 1.0, alpha: isDark ? 0.24 : 0.50)
                )
                .frame(width: totalW, height: trackH)

                // Glowing Monet Glass Active Fill (visible refracting RIGHT THROUGH the glass droplet thumb!)
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                accentColor.opacity(isDark ? 0.72 : 0.62),
                                accentColor.opacity(isDark ? 0.92 : 0.82)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: fillW, height: trackH)

                // Discrete Step Dots if stepped
                if let step, step > 0 {
                    let count = Int(round((bounds.upperBound - bounds.lowerBound) / step))
                    if count > 1 && count <= 20 {
                        ForEach(0...count, id: \.self) { idx in
                            let f = CGFloat(idx) / CGFloat(count)
                            let dotX = restThumbW * 0.5 + usableW * f
                            Circle()
                                .fill(Color.white.opacity(f <= fraction ? 0.85 : 0.38))
                                .frame(width: 3.5, height: 3.5)
                                .offset(x: dotX - 1.75)
                        }
                    }
                }

                // Optical UIGlassEffect(.clear, interactive: true) Droplet Lens Thumb
                LGNativeGlassSurface(
                    topLeft: thumbRadius,
                    topRight: thumbRadius,
                    bottomRight: thumbRadius,
                    bottomLeft: thumbRadius,
                    interactive: true,
                    glassTint: isDragging
                        ? UIColor(white: 1.0, alpha: 0.05)
                        : UIColor(white: 1.0, alpha: isDark ? 0.20 : 0.48),
                    outlineColor: UIColor(white: 1.0, alpha: isDragging ? 0.90 : 0.68)
                )
                .frame(width: thumbW, height: thumbH)
                .shadow(color: .black.opacity(isDragging ? 0.28 : 0.16), radius: isDragging ? 8 : 4, x: 0, y: 2)
                .offset(x: max(0, min(totalW - thumbW, centerX - thumbW * 0.5)))
            }
            .frame(width: totalW, height: 44)
            .contentShape(Rectangle())
            .animation(.spring(response: 0.22, dampingFraction: 0.66), value: isDragging)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging {
                            isDragging = true
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        updateValue(at: drag.location.x, totalWidth: totalW, pad: restThumbW * 0.5)
                    }
                    .onEnded { drag in
                        updateValue(at: drag.location.x, totalWidth: totalW, pad: restThumbW * 0.5)
                        isDragging = false
                    }
            )
        }
        .frame(height: 44)
    }

    private func updateValue(at x: CGFloat, totalWidth: CGFloat, pad: CGFloat) {
        let usable = max(1, totalWidth - pad * 2)
        let rawFrac = Double(min(max((x - pad) / usable, 0), 1))
        var next = bounds.lowerBound + rawFrac * (bounds.upperBound - bounds.lowerBound)
        if let step, step > 0 {
            let steps = round((next - bounds.lowerBound) / step)
            next = min(bounds.upperBound, max(bounds.lowerBound, bounds.lowerBound + steps * step))
        }
        if abs(next - value) > 0.0005 {
            let crossedStep = (step != nil) && (abs(next - value) >= (step! * 0.5))
            value = next
            if crossedStep {
                UISelectionFeedbackGenerator().selectionChanged()
            }
        }
    }
}

// MARK: - Material 3 Expressive Variable-Corner Shape (24pt outer / 6pt grouped inner)

private struct LGVariableCornerRect: Shape {
    var topLeft: CGFloat
    var topRight: CGFloat
    var bottomRight: CGFloat
    var bottomLeft: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(topLeft, topRight), .init(bottomRight, bottomLeft)) }
        set {
            topLeft = newValue.first.first
            topRight = newValue.first.second
            bottomRight = newValue.second.first
            bottomLeft = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let minDim = min(rect.width, rect.height) * 0.5
        let tl = min(max(0, topLeft), minDim)
        let tr = min(max(0, topRight), minDim)
        let br = min(max(0, bottomRight), minDim)
        let bl = min(max(0, bottomLeft), minDim)

        let minX = rect.minX
        let maxX = rect.maxX
        let minY = rect.minY
        let maxY = rect.maxY

        var p = Path()
        p.move(to: CGPoint(x: minX + tl, y: minY))
        p.addLine(to: CGPoint(x: maxX - tr, y: minY))
        if tr > 0 {
            p.addArc(center: CGPoint(x: maxX - tr, y: minY + tr),
                     radius: tr,
                     startAngle: .degrees(-90),
                     endAngle: .degrees(0),
                     clockwise: false)
        }
        p.addLine(to: CGPoint(x: maxX, y: maxY - br))
        if br > 0 {
            p.addArc(center: CGPoint(x: maxX - br, y: maxY - br),
                     radius: br,
                     startAngle: .degrees(0),
                     endAngle: .degrees(90),
                     clockwise: false)
        }
        p.addLine(to: CGPoint(x: minX + bl, y: maxY))
        if bl > 0 {
            p.addArc(center: CGPoint(x: minX + bl, y: maxY - bl),
                     radius: bl,
                     startAngle: .degrees(90),
                     endAngle: .degrees(180),
                     clockwise: false)
        }
        p.addLine(to: CGPoint(x: minX, y: minY + tl))
        if tl > 0 {
            p.addArc(center: CGPoint(x: minX + tl, y: minY + tl),
                     radius: tl,
                     startAngle: .degrees(180),
                     endAngle: .degrees(270),
                     clockwise: false)
        }
        p.closeSubpath()
        return p
    }
}

private enum LGM3TileSlot {
    case single
    case top
    case middle
    case bottom

    func radii(useM3Asymmetric: Bool, roundness: CGFloat = 0.75) -> (tl: CGFloat, tr: CGFloat, br: CGFloat, bl: CGFloat) {
        let t = min(max(roundness, 0.0), 1.0)
        let outer: CGFloat = 10.0 + 18.0 * t
        if !useM3Asymmetric {
            return (outer, outer, outer, outer)
        }
        let inner: CGFloat = 4.0 + 6.0 * t
        switch self {
        case .single: return (outer, outer, outer, outer)
        case .top:    return (outer, outer, inner, inner)
        case .middle: return (inner, inner, inner, inner)
        case .bottom: return (inner, inner, outer, outer)
        }
    }

    func shape(useM3Asymmetric: Bool = true, roundness: CGFloat = 0.75) -> LGVariableCornerRect {
        let r = radii(useM3Asymmetric: useM3Asymmetric, roundness: roundness)
        return LGVariableCornerRect(topLeft: r.tl, topRight: r.tr, bottomRight: r.br, bottomLeft: r.bl)
    }
}

// MARK: - OkLCh / M3 Expressive Theme Bridge (LGMaterialYouPalette -> ExpressiveColors)

private struct LGM3ThemeSnapshot {
    let palette: LGMaterialYouPalette
    let expressive: ExpressiveColors

    static func resolve(isDark: Bool) -> LGM3ThemeSnapshot {
        let cfg = LGConfig.sharedInstance()
        let p = LGMaterialYouPalette.make(
            seed: cfg.activeSeedColor(),
            isDark: isDark,
            chromaBoost: cfg.materialChromaBoost
        )
        let colors = ExpressiveColors(
            primary: Color(uiColor: p.primary),
            onPrimary: Color(uiColor: p.onPrimary),
            onPrimaryContainer: Color(uiColor: p.onPrimaryContainer),
            surfaceContainerHighest: Color(uiColor: p.surfaceContainerHighest),
            outline: Color(uiColor: p.outline),
            primaryContainer: Color(uiColor: p.primaryContainer),
            surfaceContainer: Color(uiColor: p.surfaceContainer),
            onSurfaceVariant: Color(uiColor: p.onSurfaceVariant),
            onSurface: Color(uiColor: p.onSurface),
            surfaceContainerLow: Color(uiColor: p.surfaceContainerLow),
            secondaryContainer: Color(uiColor: p.secondaryContainer),
            onSecondaryContainer: Color(uiColor: p.onSecondaryContainer),
            outlineVariant: Color(uiColor: p.outlineVariant),
            tertiaryContainer: Color(uiColor: p.tertiaryContainer),
            onTertiaryContainer: Color(uiColor: p.onTertiaryContainer),
            inverseSurface: Color(uiColor: p.inverseSurface),
            inverseOnSurface: Color(uiColor: p.inverseOnSurface),
            inversePrimary: Color(uiColor: p.inversePrimary),
            surfaceContainerHigh: Color(uiColor: p.surfaceContainerHigh)
        )
        return LGM3ThemeSnapshot(palette: p, expressive: colors)
    }
}

// MARK: - Observable Config & Vault ViewModel

@MainActor
private final class LGStudioViewModel: ObservableObject {
    @Published var customUIEnabled: Bool {
        didSet { if !isSyncing { LGConfig.sharedInstance().customUIEnabled = customUIEnabled } }
    }
    @Published var visualModeRaw: Int {
        didSet {
            if !isSyncing, let mode = LGVisualMode(rawValue: visualModeRaw) {
                LGConfig.sharedInstance().visualMode = mode
            }
        }
    }
    @Published var expressiveAsymmetricCorners: Bool {
        didSet { if !isSyncing { LGConfig.sharedInstance().expressiveAsymmetricCorners = expressiveAsymmetricCorners } }
    }
    @Published var extractSeedFromWallpaper: Bool {
        didSet { if !isSyncing { LGConfig.sharedInstance().extractSeedFromWallpaper = extractSeedFromWallpaper } }
    }
    @Published var clearCrystalLens: Bool {
        didSet { if !isSyncing { LGConfig.sharedInstance().clearCrystalLens = clearCrystalLens } }
    }
    @Published var antiDeleteEnabled: Bool {
        didSet { if !isSyncing { LGConfig.sharedInstance().antiDeleteEnabled = antiDeleteEnabled } }
    }
    @Published var editHistoryEnabled: Bool {
        didSet { if !isSyncing { LGConfig.sharedInstance().editHistoryEnabled = editHistoryEnabled } }
    }
    @Published var seedColorHex: String {
        didSet { if !isSyncing { LGConfig.sharedInstance().seedColorHex = seedColorHex } }
    }
    @Published var chromaBoost: Double {
        didSet { if !isSyncing { LGConfig.sharedInstance().materialChromaBoost = CGFloat(chromaBoost) } }
    }
    @Published var bubbleCornerRadius: Double {
        didSet { if !isSyncing { LGConfig.sharedInstance().bubbleCornerRadius = CGFloat(bubbleCornerRadius) } }
    }
    @Published var interfaceRoundness: Double {
        didSet { if !isSyncing { LGConfig.sharedInstance().interfaceRoundness = CGFloat(interfaceRoundness) } }
    }
    @Published var glassDensity: Double {
        didSet { if !isSyncing { LGConfig.sharedInstance().glassBlurIntensity = CGFloat(glassDensity) } }
    }

    @Published var savedDeletedCount: Int = 0
    @Published var trackedEditedCount: Int = 0
    @Published var totalRevisionsCount: Int = 0
    @Published var databaseKB: Double = 0
    @Published var paletteTick: Int = 0

    private var isSyncing = false
    private var observers: [NSObjectProtocol] = []

    /// Mode helpers:
    /// 0 = Гибрид (Shapes = Material 3, Material = Liquid Glass)
    /// 1 = Liquid Glass (Shapes = Apple Continuous Capsules, Material = Liquid Glass, Controls = Liquid Glass)
    /// 2 = Material 3 (Shapes = Material 3, Material = Opaque Tonal M3, Controls = ExpressiveUI M3)
    var isPureLiquidGlass: Bool { visualModeRaw == 1 }
    var isHybridM3Glass: Bool { visualModeRaw == 0 }
    var isPureMaterial3: Bool { visualModeRaw == 2 }
    var usesGlassMaterial: Bool { visualModeRaw == 0 || visualModeRaw == 1 }
    var usesM3Shapes: Bool { visualModeRaw == 0 || visualModeRaw == 2 }

    var interfaceRoundnessLabel: String {
        if interfaceRoundness < 0.22 { return "Квадратные" }
        if interfaceRoundness < 0.58 { return "Сквиркл" }
        if interfaceRoundness < 0.88 { return "Мягкие" }
        return "Круглые"
    }

    init() {
        let cfg = LGConfig.sharedInstance()
        self.customUIEnabled = cfg.customUIEnabled
        self.visualModeRaw = cfg.visualMode.rawValue
        self.expressiveAsymmetricCorners = cfg.expressiveAsymmetricCorners
        self.extractSeedFromWallpaper = cfg.extractSeedFromWallpaper
        self.clearCrystalLens = cfg.clearCrystalLens
        self.antiDeleteEnabled = cfg.antiDeleteEnabled
        self.editHistoryEnabled = cfg.editHistoryEnabled
        self.seedColorHex = cfg.seedColorHex.uppercased()
        self.chromaBoost = Double(cfg.materialChromaBoost)
        self.bubbleCornerRadius = Double(cfg.bubbleCornerRadius)
        self.interfaceRoundness = Double(cfg.interfaceRoundness)
        self.glassDensity = Double(cfg.glassBlurIntensity)
        refreshStats()

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: Notification.Name("com.liquidgram.configDidChange"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.paletteTick &+= 1
            }
        })
        observers.append(nc.addObserver(forName: Notification.Name("com.liquidgram.vaultDidUpdate"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshStats()
            }
        })
    }

    deinit {
        for obs in observers {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func syncFromConfig() {
        isSyncing = true
        let cfg = LGConfig.sharedInstance()
        customUIEnabled = cfg.customUIEnabled
        visualModeRaw = cfg.visualMode.rawValue
        expressiveAsymmetricCorners = cfg.expressiveAsymmetricCorners
        extractSeedFromWallpaper = cfg.extractSeedFromWallpaper
        clearCrystalLens = cfg.clearCrystalLens
        antiDeleteEnabled = cfg.antiDeleteEnabled
        editHistoryEnabled = cfg.editHistoryEnabled
        seedColorHex = cfg.seedColorHex.uppercased()
        chromaBoost = Double(cfg.materialChromaBoost)
        bubbleCornerRadius = Double(cfg.bubbleCornerRadius)
        interfaceRoundness = Double(cfg.interfaceRoundness)
        glassDensity = Double(cfg.glassBlurIntensity)
        isSyncing = false
        paletteTick &+= 1
    }

    func refreshStats() {
        let st = LGMessageVault.sharedInstance().fetchStats()
        savedDeletedCount = Int(st.savedDeletedCount)
        trackedEditedCount = Int(st.trackedEditedMessagesCount)
        totalRevisionsCount = Int(st.totalRevisionsCount)
        databaseKB = Double(st.databaseBytes) / 1024.0
    }
}

// MARK: - Material 3 Seed Swatch Definition

private struct LGM3SeedPreset: Identifiable {
    let hex: String
    let name: String
    let color: Color
    var id: String { hex }

    static let presets: [LGM3SeedPreset] = [
        .init(hex: "#6750A4", name: "Iris",    color: Color(.sRGB, red: 0x67 / 255.0, green: 0x50 / 255.0, blue: 0xA4 / 255.0, opacity: 1)),
        .init(hex: "#006874", name: "Lagoon",  color: Color(.sRGB, red: 0x00 / 255.0, green: 0x68 / 255.0, blue: 0x74 / 255.0, opacity: 1)),
        .init(hex: "#B90063", name: "Berry",   color: Color(.sRGB, red: 0xB9 / 255.0, green: 0x00 / 255.0, blue: 0x63 / 255.0, opacity: 1)),
        .init(hex: "#006D3B", name: "Emerald", color: Color(.sRGB, red: 0x00 / 255.0, green: 0x6D / 255.0, blue: 0x3B / 255.0, opacity: 1)),
        .init(hex: "#7D5700", name: "Amber",   color: Color(.sRGB, red: 0x7D / 255.0, green: 0x57 / 255.0, blue: 0x00 / 255.0, opacity: 1)),
        .init(hex: "#345CA8", name: "Cobalt",  color: Color(.sRGB, red: 0x34 / 255.0, green: 0x5C / 255.0, blue: 0xA8 / 255.0, opacity: 1))
    ]
}

// MARK: - Main Adaptive LiquidGram Studio View (ExpressiveUI M3 x Native iOS 27 Liquid Glass)

private struct LGExpressiveStudioView: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = LGStudioViewModel()
    @StateObject private var snackbars = ExpressiveSnackbarHostState()

    @State private var heroShapeIndex: Int = 0
    @State private var showClearVaultConfirm: Bool = false

    let onDismiss: () -> Void
    let onOpenDemoHistory: () -> Void
    let onSwitchAppIcon: (@escaping (String) -> Void) -> Void

    private static let heroShapes: [(label: String, polygon: ExpressiveRoundedPolygon)] = [
        ("12-Cookie", ExpressiveMaterialShapes.cookie12Sided),
        ("Sunny",     ExpressiveMaterialShapes.sunny),
        ("Clover",    ExpressiveMaterialShapes.clover4Leaf),
        ("Flower",    ExpressiveMaterialShapes.flower),
        ("Burst",     ExpressiveMaterialShapes.softBurst),
        ("Bun",       ExpressiveMaterialShapes.bun),
        ("Heart",     ExpressiveMaterialShapes.heart)
    ]

    var body: some View {
        let _ = model.paletteTick
        let theme = LGM3ThemeSnapshot.resolve(isDark: colorScheme == .dark)
        let p = theme.palette
        let c = theme.expressive

        ZStack {
            studioBackdrop(palette: p, colors: c)
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    heroHeaderCard(palette: p, colors: c)
                    liveGroupedChatPreview(palette: p, colors: c)

                    sectionHeader(model.isPureLiquidGlass ? "ДВИЖОК LIQUID GLASS IOS 27" : "ВИЗУАЛЬНЫЙ ДВИЖОК M3 × GLASS", colors: c)
                    visualEngineGroup(palette: p, colors: c)

                    sectionHeader("ПАЛИТРА MATERIAL YOU (OKLCH MONET)", colors: c)
                    monetPaletteGroup(palette: p, colors: c)

                    sectionHeader("ПРИВАТНОСТЬ И БАЗА MTPROTO", colors: c)
                    privacyVaultGroup(palette: p, colors: c)
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 116)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            bottomActionToolbar(palette: p, colors: c)
                .padding(16)
        }
        .overlay(alignment: .bottom) {
            ExpressiveSnackbarHost(snackbars)
                .padding(.horizontal, 16)
                .padding(.bottom, 92)
        }
        .expressiveColors(c)
        .animation(ExpressiveMotion.fastSpatial, value: model.visualModeRaw)
        .alert("Очистить базу сообщений?", isPresented: $showClearVaultConfirm) {
            Button("Отмена", role: .cancel) {}
            Button("Очистить", role: .destructive) {
                LGMessageVault.sharedInstance().clearAllHistory()
                model.refreshStats()
                Task { await snackbars.showSnackbar("История правок и удалений очищена") }
            }
        } message: {
            Text("Все сохранённые версии правок и метки удалённых сообщений будут удалены из локальной SQLite базы.")
        }
    }

    // MARK: - Dynamic Backdrop (Rich Refractive Mesh in Glass/Hybrid, Pure Surface in M3)

    @ViewBuilder
    private func studioBackdrop(palette: LGMaterialYouPalette, colors: ExpressiveColors) -> some View {
        if model.usesGlassMaterial {
            ZStack {
                Color(uiColor: palette.surface)
                LinearGradient(
                    colors: [
                        colors.primary.opacity(palette.isDark ? 0.36 : 0.24),
                        colors.surfaceContainer,
                        colors.tertiaryContainer.opacity(palette.isDark ? 0.42 : 0.48)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(colors.primary.opacity(palette.isDark ? 0.32 : 0.24))
                    .frame(width: 280, height: 280)
                    .blur(radius: 48)
                    .offset(x: -110, y: -220)
                Circle()
                    .fill(colors.tertiaryContainer.opacity(palette.isDark ? 0.40 : 0.55))
                    .frame(width: 260, height: 260)
                    .blur(radius: 52)
                    .offset(x: 120, y: 160)
            }
        } else {
            Color(uiColor: palette.surface)
        }
    }

    // MARK: - Native System iOS 27 UISwitch & UISlider (Authentic UIKit Liquid Glass Controls)

    @ViewBuilder
    private func adaptiveToggle<LabelContent: View>(
        isOn: Binding<Bool>,
        palette: LGMaterialYouPalette,
        colors: ExpressiveColors,
        @ViewBuilder label: @escaping () -> LabelContent
    ) -> some View {
        if model.isPureLiquidGlass {
            // Authentic system iOS 27 UIKit UISwitch (native Liquid Glass expanding water-droplet capsule)
            HStack(spacing: 12) {
                label()
                Spacer(minLength: 0)
                LGSystemUISwitch(isOn: isOn, onTint: nil)
            }
        } else if model.isHybridM3Glass {
            // Hybrid: M3 Switch geometry & checkmark + Liquid Glass material
            LGLiquidGlassToggleRow(
                isOn: isOn,
                accentColor: colors.primary,
                accentUIColor: palette.primary,
                isDark: palette.isDark,
                useM3Shape: true,
                label: label
            )
        } else {
            // Pure Material 3 Expressive Switch from ExpressiveUI
            Toggle(isOn: isOn, label: label)
                .toggleStyle(.expressive)
        }
    }

    @ViewBuilder
    private func adaptiveSlider(
        value: Binding<Double>,
        in bounds: ClosedRange<Double>,
        step: Double? = nil,
        palette: LGMaterialYouPalette,
        colors: ExpressiveColors
    ) -> some View {
        if model.isPureLiquidGlass {
            // Authentic system iOS 27 UIKit UISlider (native magnifying Liquid Glass capsule thumb + discrete step ticks)
            LGSystemUISliderRow(
                value: value,
                bounds: bounds,
                step: step,
                isDark: palette.isDark
            )
        } else if model.isHybridM3Glass {
            // Hybrid: M3 thick 16pt track & vertical bar shape + Liquid Glass material
            LGLiquidGlassSlider(
                value: value,
                bounds: bounds,
                step: step,
                accentColor: colors.primary,
                accentUIColor: palette.primary,
                isDark: palette.isDark,
                useM3Shape: true
            )
        } else {
            // Pure Material 3 Expressive Slider from ExpressiveUI
            if let step {
                ExpressiveSlider(value: value, in: bounds, step: step)
            } else {
                ExpressiveSlider(value: value, in: bounds)
            }
        }
    }

    // MARK: - Section Header

    private func sectionHeader(_ text: String, colors: ExpressiveColors) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .tracking(0.8)
            .foregroundStyle(colors.primary)
            .padding(.leading, 8)
            .padding(.bottom, -10)
    }

    // MARK: - Adaptive Tile Container (M3 24/6pt Grouped vs Apple 22pt Floating Liquid Glass)

    private func adaptiveTile<Content: View>(
        slot: LGM3TileSlot,
        palette: LGMaterialYouPalette,
        colors: ExpressiveColors,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let useAsymmetricM3 = model.usesM3Shapes
        let roundFrac = CGFloat(model.interfaceRoundness)
        let r = slot.radii(useM3Asymmetric: useAsymmetricM3, roundness: roundFrac)

        return content()
            .padding(.horizontal, 18)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if model.usesGlassMaterial {
                    LGNativeGlassSurface(
                        topLeft: r.tl,
                        topRight: r.tr,
                        bottomRight: r.br,
                        bottomLeft: r.bl,
                        interactive: false,
                        glassTint: model.isPureLiquidGlass
                            ? nil
                            : palette.surfaceContainerHigh.withAlphaComponent(palette.isDark ? 0.16 : 0.22),
                        outlineColor: UIColor(white: 1.0, alpha: palette.isDark ? 0.26 : 0.54)
                    )
                } else {
                    slot.shape(useM3Asymmetric: true, roundness: roundFrac)
                        .fill(colors.surfaceContainerLow)
                }
            }
    }

    private var groupTileSpacing: CGFloat {
        model.isPureLiquidGlass ? 8 : 2
    }

    // MARK: - 1. Hero Header Card ("Liquid\nGram" Clean 2-Line Stack)

    private func heroHeaderCard(palette: LGMaterialYouPalette, colors: ExpressiveColors) -> some View {
        let currentHero = Self.heroShapes[heroShapeIndex % Self.heroShapes.count]
        let badgeTag: String = {
            if model.isPureLiquidGlass { return "GLASS" }
            if model.isHybridM3Glass { return "HYBRID" }
            return "M3E"
        }()
        let titleFG: Color = model.usesGlassMaterial ? colors.onSurface : colors.onPrimaryContainer

        return HStack(spacing: 16) {
            Button {
                hapticLight()
                withAnimation(ExpressiveMotion.fastSpatial) {
                    heroShapeIndex = (heroShapeIndex + 1) % Self.heroShapes.count
                }
            } label: {
                ZStack {
                    if model.isPureLiquidGlass {
                        LGNativeGlassSurface(
                            topLeft: 30, topRight: 30, bottomRight: 30, bottomLeft: 30,
                            interactive: true,
                            glassTint: palette.primary.withAlphaComponent(0.32),
                            outlineColor: UIColor(white: 1.0, alpha: 0.70)
                        )
                        .frame(width: 60, height: 60)
                    } else if model.isHybridM3Glass {
                        currentHero.polygon
                            .fill(colors.primary.opacity(0.35))
                            .overlay(currentHero.polygon.stroke(Color.white.opacity(0.65), lineWidth: 1.2))
                            .frame(width: 60, height: 60)
                    } else {
                        currentHero.polygon
                            .fill(colors.primary)
                            .frame(width: 60, height: 60)
                    }
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(model.usesGlassMaterial ? colors.primary : colors.onPrimary)
                }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                // Explicit two-line "Liquid" / "Gram" break so it never wraps as "LiquidGr / am"!
                VStack(alignment: .leading, spacing: -3) {
                    Text("Liquid")
                        .font(.system(size: 25, weight: .black, design: .rounded))
                        .foregroundStyle(titleFG)
                        .fixedSize(horizontal: true, vertical: true)

                    HStack(alignment: .center, spacing: 8) {
                        Text("Gram")
                            .font(.system(size: 25, weight: .black, design: .rounded))
                            .foregroundStyle(titleFG)
                            .fixedSize(horizontal: true, vertical: true)

                        Text(badgeTag)
                            .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                            .foregroundStyle(colors.onTertiaryContainer)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(colors.tertiaryContainer, in: Capsule())
                            .fixedSize(horizontal: true, vertical: true)
                    }
                }

                Text(
                    model.isPureLiquidGlass
                        ? "Чистое оптическое стекло iOS 27"
                        : (model.isHybridM3Glass
                            ? "Формы Material 3 × Материал Liquid Glass"
                            : "Настоящий тональный Material 3 Expressive")
                )
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(titleFG.opacity(0.84))

                Text("Нажми на фигуру (\(currentHero.label))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(titleFG.opacity(0.65))
            }

            Spacer(minLength: 0)

            ExpressiveLoadingIndicator(contained: false)
                .scaleEffect(0.80)
        }
        .padding(18)
        .background {
            if model.usesGlassMaterial {
                LGNativeGlassSurface(
                    topLeft: 28, topRight: 28, bottomRight: 28, bottomLeft: 28,
                    interactive: false,
                    glassTint: palette.primary.withAlphaComponent(palette.isDark ? 0.20 : 0.16),
                    outlineColor: UIColor(white: 1.0, alpha: palette.isDark ? 0.34 : 0.62)
                )
            } else {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(colors.primaryContainer)
            }
        }
    }

    // MARK: - 2. Live Grouped Chat Preview (Glass vs Hybrid M3-Shape+Glass vs Tonal M3)

    private func liveGroupedChatPreview(palette: LGMaterialYouPalette, colors: ExpressiveColors) -> some View {
        let R = CGFloat(model.bubbleCornerRadius)
        let useAsym = model.usesM3Shapes && model.expressiveAsymmetricCorners
        let r: CGFloat = useAsym ? 6 : R

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Живой предпросмотр чата", systemImage: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(colors.onSurfaceVariant)
                Spacer()
                Text(useAsym ? "M3 \(Int(R))/\(Int(r))pt" : "Glass \(Int(R))pt")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(colors.primary)
            }

            ZStack {
                LinearGradient(
                    colors: [
                        colors.primary.opacity(palette.isDark ? 0.44 : 0.32),
                        colors.tertiaryContainer.opacity(palette.isDark ? 0.55 : 0.65),
                        colors.surfaceContainerHighest
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay(alignment: .topTrailing) {
                    ExpressiveMaterialShapes.clover8Leaf
                        .fill(colors.primary.opacity(0.26))
                        .frame(width: 112, height: 112)
                        .offset(x: 16, y: -16)
                }
                .overlay(alignment: .bottomLeading) {
                    ExpressiveMaterialShapes.sunny
                        .fill(colors.tertiaryContainer.opacity(0.48))
                        .frame(width: 96, height: 96)
                        .offset(x: -14, y: 18)
                }

                VStack(spacing: 8) {
                    // Grouped Incoming Bubbles
                    VStack(alignment: .leading, spacing: model.isPureLiquidGlass ? 5 : 2) {
                        HStack {
                            Text("Все сообщения реально в стекле!")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(colors.onSurface)
                            Spacer(minLength: 4)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .frame(maxWidth: 268, alignment: .leading)
                        .background {
                            if model.usesGlassMaterial {
                                LGNativeGlassSurface(
                                    topLeft: R, topRight: R, bottomRight: R, bottomLeft: r,
                                    interactive: false,
                                    glassTint: nil
                                )
                            } else {
                                let shape = LGVariableCornerRect(topLeft: R, topRight: R, bottomRight: R, bottomLeft: r)
                                shape.fill(colors.surfaceContainerHigh)
                                    .overlay(shape.stroke(colors.outlineVariant.opacity(0.45), lineWidth: 1))
                            }
                        }

                        HStack(spacing: 8) {
                            Text("А в Гибриде — формы M3 из стекла")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(colors.onSurface)
                            Spacer(minLength: 2)
                            Text("🗑 Удалено")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(uiColor: palette.onErrorContainer))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color(uiColor: palette.errorContainer), in: Capsule())
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .frame(maxWidth: 292, alignment: .leading)
                        .background {
                            if model.usesGlassMaterial {
                                LGNativeGlassSurface(
                                    topLeft: r, topRight: R, bottomRight: R, bottomLeft: R,
                                    interactive: false,
                                    glassTint: nil
                                )
                            } else {
                                let shape = LGVariableCornerRect(topLeft: r, topRight: R, bottomRight: R, bottomLeft: R)
                                shape.fill(colors.surfaceContainerHigh)
                                    .overlay(shape.stroke(colors.outlineVariant.opacity(0.45), lineWidth: 1))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // Outgoing Bubble (Glass in LiquidGlass & Hybrid; Opaque primaryContainer in Material 3)
                    HStack(spacing: 8) {
                        Text(model.isPureMaterial3 ? "Тональный контейнер M3" : "Стеклянный пузырь iOS 27")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(model.usesGlassMaterial ? colors.onSurface : colors.onPrimaryContainer)

                        Button {
                            hapticLight()
                            onOpenDemoHistory()
                        } label: {
                            Text("✏️ Изм. (3)")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(colors.onTertiaryContainer)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(colors.tertiaryContainer, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background {
                        if model.usesGlassMaterial {
                            LGNativeGlassSurface(
                                topLeft: R, topRight: R, bottomRight: r, bottomLeft: R,
                                interactive: false,
                                glassTint: palette.primary.withAlphaComponent(CGFloat(model.glassDensity) * 0.30)
                            )
                        } else {
                            let shape = LGVariableCornerRect(topLeft: R, topRight: R, bottomRight: r, bottomLeft: R)
                            shape.fill(colors.primaryContainer)
                                .overlay(shape.stroke(colors.outlineVariant.opacity(0.35), lineWidth: 1))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(14)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .padding(16)
        .background {
            if model.usesGlassMaterial {
                LGNativeGlassSurface(
                    topLeft: 26, topRight: 26, bottomRight: 26, bottomLeft: 26,
                    interactive: false,
                    glassTint: nil
                )
            } else {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(colors.surfaceContainerLow)
            }
        }
    }

    // MARK: - 3. Visual Engine Group (Switches & Sliders adapt to Liquid Glass / Hybrid / M3!)

    private func visualEngineGroup(palette: LGMaterialYouPalette, colors: ExpressiveColors) -> some View {
        VStack(spacing: groupTileSpacing) {
            adaptiveTile(slot: .top, palette: palette, colors: colors) {
                adaptiveToggle(isOn: $model.customUIEnabled, palette: palette, colors: colors) {
                    rowLabel(
                        title: "Кастомный интерфейс всего Telegram",
                        subtitle: "Применяет выбранный стиль ко вкладкам, панелям, настройкам, спискам и чатам",
                        colors: colors
                    )
                }
            }

            adaptiveTile(slot: .middle, palette: palette, colors: colors) {
                VStack(alignment: .leading, spacing: 12) {
                    rowLabel(
                        title: "Режим дизайна и контролов",
                        subtitle: "Гибрид: формы M3 из стекла · Glass: всё в стекле · Material 3: тональный M3",
                        colors: colors
                    )

                    if model.isPureLiquidGlass {
                        liquidGlassModePicker(palette: palette, colors: colors)
                    } else {
                        ExpressiveConnectedButtonGroup(
                            selection: $model.visualModeRaw,
                            options: [
                                .init(value: 0, label: "Гибрид", systemImage: "sparkles"),
                                .init(value: 2, label: "Material 3", systemImage: "paintpalette.fill"),
                                .init(value: 1, label: "Glass", systemImage: "drop.fill")
                            ]
                        )
                    }
                }
            }

            adaptiveTile(slot: .middle, palette: palette, colors: colors) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Скругление интерфейса")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(colors.onSurface)
                        Spacer()
                        Text("\(model.interfaceRoundnessLabel) · \(Int(round(model.interfaceRoundness * 100)))%")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(colors.primary)
                    }

                    Text("Кнопки навигации, таб-бар, поиск, карточки и панели")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(colors.onSurfaceVariant)

                    adaptiveSlider(value: $model.interfaceRoundness, in: 0.0...1.0, step: 0.05, palette: palette, colors: colors)

                    HStack(spacing: 6) {
                        roundnessPresetChip(title: "Квадрат", value: 0.20, colors: colors)
                        roundnessPresetChip(title: "Сквиркл", value: 0.50, colors: colors)
                        roundnessPresetChip(title: "Мягкие", value: 0.75, colors: colors)
                        roundnessPresetChip(title: "Круглые", value: 1.00, colors: colors)
                    }
                    .padding(.top, 2)
                }
            }

            if model.usesM3Shapes {
                adaptiveTile(slot: .middle, palette: palette, colors: colors) {
                    adaptiveToggle(isOn: $model.expressiveAsymmetricCorners, palette: palette, colors: colors) {
                        rowLabel(
                            title: "Асимметричные углы пузырей M3",
                            subtitle: "Внешние углы \(Int(model.bubbleCornerRadius))pt и внутренние стыки 6pt",
                            colors: colors
                        )
                    }
                }
            }

            adaptiveTile(slot: .middle, palette: palette, colors: colors) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Радиус скругления пузырей")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(colors.onSurface)
                        Spacer()
                        Text("\(Int(model.bubbleCornerRadius)) pt")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(colors.primary)
                    }
                    adaptiveSlider(value: $model.bubbleCornerRadius, in: 14...28, step: 2, palette: palette, colors: colors)
                }
            }

            adaptiveTile(slot: .middle, palette: palette, colors: colors) {
                adaptiveToggle(isOn: $model.clearCrystalLens, palette: palette, colors: colors) {
                    rowLabel(
                        title: "Кристальная линза iOS 27 (.clear)",
                        subtitle: "Чистое оптическое преломление UIGlassEffect без матового блюра",
                        colors: colors
                    )
                }
            }

            adaptiveTile(slot: .bottom, palette: palette, colors: colors) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Плотность оттенка стекла")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(colors.onSurface)
                        Spacer()
                        Text("\(Int(model.glassDensity * 100))%")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(colors.primary)
                    }
                    adaptiveSlider(value: $model.glassDensity, in: 0.15...0.90, palette: palette, colors: colors)
                }
            }
        }
    }

    private func liquidGlassModePicker(palette: LGMaterialYouPalette, colors: ExpressiveColors) -> some View {
        let items: [(val: Int, title: String, icon: String)] = [
            (0, "Гибрид", "sparkles"),
            (2, "Material 3", "paintpalette.fill"),
            (1, "Glass", "drop.fill")
        ]
        return HStack(spacing: 6) {
            ForEach(items, id: \.val) { item in
                let selected = (model.visualModeRaw == item.val)
                Button {
                    hapticLight()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                        model.visualModeRaw = item.val
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: item.icon)
                            .font(.system(size: 12, weight: .bold))
                        Text(item.title)
                            .font(.system(size: 13, weight: .bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selected ? colors.primary : colors.onSurface.opacity(0.75))
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background {
                        if selected {
                            LGNativeGlassSurface(
                                topLeft: 19, topRight: 19, bottomRight: 19, bottomLeft: 19,
                                interactive: true,
                                glassTint: palette.primary.withAlphaComponent(0.24),
                                outlineColor: UIColor(white: 1.0, alpha: 0.80)
                            )
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background {
            LGNativeGlassSurface(
                topLeft: 23, topRight: 23, bottomRight: 23, bottomLeft: 23,
                interactive: false,
                glassTint: UIColor(white: palette.isDark ? 0.8 : 0.2, alpha: 0.08)
            )
        }
    }

    // MARK: - 4. OkLCh Material You Palette Group

    private func monetPaletteGroup(palette: LGMaterialYouPalette, colors: ExpressiveColors) -> some View {
        VStack(spacing: groupTileSpacing) {
            adaptiveTile(slot: .top, palette: palette, colors: colors) {
                adaptiveToggle(isOn: $model.extractSeedFromWallpaper, palette: palette, colors: colors) {
                    rowLabel(
                        title: "Динамический Monet из обоев чата",
                        subtitle: "Автоматически строит OkLCh-палитру из доминантного тона обоев",
                        colors: colors
                    )
                }
            }

            adaptiveTile(slot: .middle, palette: palette, colors: colors) {
                VStack(alignment: .leading, spacing: 12) {
                    rowLabel(
                        title: "Базовый оттенок Seed",
                        subtitle: model.isPureLiquidGlass
                            ? "Оттенок преломления и стеклянных ползунков"
                            : "Активный акцент морфится в 12-лепестковый Cookie",
                        colors: colors
                    )

                    HStack(spacing: 10) {
                        ForEach(LGM3SeedPreset.presets) { preset in
                            let isSelected = !model.extractSeedFromWallpaper && (model.seedColorHex.uppercased() == preset.hex)
                            Button {
                                hapticLight()
                                withAnimation(ExpressiveMotion.fastSpatial) {
                                    model.extractSeedFromWallpaper = false
                                    model.seedColorHex = preset.hex
                                }
                            } label: {
                                ZStack {
                                    if isSelected && model.usesM3Shapes {
                                        ExpressiveMaterialShapes.cookie12Sided
                                            .fill(preset.color)
                                            .frame(width: 46, height: 46)
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 15, weight: .black))
                                            .foregroundStyle(.white)
                                    } else {
                                        Circle()
                                            .fill(preset.color)
                                            .frame(width: isSelected ? 44 : 36, height: isSelected ? 44 : 36)
                                            .overlay {
                                                if isSelected {
                                                    Circle().stroke(Color.white, lineWidth: 2.5)
                                                }
                                            }
                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 14, weight: .black))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 4) {
                        tonalTokenSwatch("P", fill: colors.primary, fg: colors.onPrimary)
                        tonalTokenSwatch("PC", fill: colors.primaryContainer, fg: colors.onPrimaryContainer)
                        tonalTokenSwatch("SC", fill: colors.secondaryContainer, fg: colors.onSecondaryContainer)
                        tonalTokenSwatch("TC", fill: colors.tertiaryContainer, fg: colors.onTertiaryContainer)
                        tonalTokenSwatch("SH", fill: colors.surfaceContainerHigh, fg: colors.onSurface)
                        tonalTokenSwatch("INV", fill: colors.inverseSurface, fg: colors.inverseOnSurface)
                    }
                }
            }

            adaptiveTile(slot: .bottom, palette: palette, colors: colors) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Насыщенность OkLCh Chroma")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(colors.onSurface)
                        Spacer()
                        Text(String(format: "%.2fx", model.chromaBoost))
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(colors.primary)
                    }
                    adaptiveSlider(value: $model.chromaBoost, in: 0.60...1.50, palette: palette, colors: colors)
                }
            }
        }
    }

    private func tonalTokenSwatch(_ code: String, fill: Color, fg: Color) -> some View {
        Text(code)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity)
            .frame(height: 26)
            .background(fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - 5. MTProto Anti-Delete & SQLite Edit Vault Group

    private func privacyVaultGroup(palette: LGMaterialYouPalette, colors: ExpressiveColors) -> some View {
        VStack(spacing: groupTileSpacing) {
            adaptiveTile(slot: .top, palette: palette, colors: colors) {
                adaptiveToggle(isOn: $model.antiDeleteEnabled, palette: palette, colors: colors) {
                    rowLabel(
                        title: "Сохранять удалённые (Anti-Delete)",
                        subtitle: "Перехват TL updateDeleteMessages без рассинхрона PTS очереди",
                        colors: colors
                    )
                }
            }

            adaptiveTile(slot: .middle, palette: palette, colors: colors) {
                adaptiveToggle(isOn: $model.editHistoryEnabled, palette: palette, colors: colors) {
                    rowLabel(
                        title: "История изменений (Anti-Edit)",
                        subtitle: "Запись всех ревизий текста в SQLite WAL + подсветка Diff",
                        colors: colors
                    )
                }
            }

            adaptiveTile(slot: .bottom, palette: palette, colors: colors) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Локальное хранилище SQLite WAL")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(colors.onSurface)
                            Text(String(format: "Размер базы: %.1f КБ · Активный мониторинг", model.databaseKB))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(colors.onSurfaceVariant)
                        }
                        Spacer()
                        ExpressiveLinearWavyProgressIndicator()
                            .frame(width: 84)
                    }

                    HStack(spacing: 8) {
                        statCard(
                            value: "\(model.savedDeletedCount)",
                            label: "Удалено",
                            fill: Color(uiColor: palette.errorContainer),
                            fg: Color(uiColor: palette.onErrorContainer),
                            palette: palette
                        )
                        statCard(
                            value: "\(model.trackedEditedCount)",
                            label: "Изменено",
                            fill: colors.tertiaryContainer,
                            fg: colors.onTertiaryContainer,
                            palette: palette
                        )
                        statCard(
                            value: "\(model.totalRevisionsCount)",
                            label: "Версий",
                            fill: colors.secondaryContainer,
                            fg: colors.onSecondaryContainer,
                            palette: palette
                        )
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button {
                                hapticLight()
                                onOpenDemoHistory()
                            } label: {
                                Label("Демо правок", systemImage: "clock.arrow.circlepath")
                            }
                            .buttonStyle(.expressive(.tonal, size: .small))

                            Button {
                                hapticLight()
                                onSwitchAppIcon { msg in
                                    Task { await snackbars.showSnackbar(LocalizedStringKey(msg)) }
                                }
                            } label: {
                                Label("Иконка Liquid", systemImage: "app.badge.sparkles")
                            }
                            .buttonStyle(.expressive(.outlined, size: .small))

                            Button {
                                hapticMedium()
                                showClearVaultConfirm = true
                            } label: {
                                Label("Очистить", systemImage: "trash")
                            }
                            .buttonStyle(.expressive(.outlined, size: .small))
                        }
                    }
                }
            }
        }
    }

    private func roundnessPresetChip(title: String, value: Double, colors: ExpressiveColors) -> some View {
        let isSelected = abs(model.interfaceRoundness - value) < 0.03
        let chipR: CGFloat = 6.0 + 11.0 * CGFloat(value)
        return Button {
            hapticLight()
            withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                model.interfaceRoundness = value
            }
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: isSelected ? .bold : .semibold, design: .rounded))
                .foregroundStyle(isSelected ? colors.onPrimary : colors.onSurface)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: chipR, style: .continuous)
                        .fill(isSelected ? colors.primary : colors.surfaceContainerHigh.opacity(0.65))
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bottom Floating Action Toolbar (Liquid Glass Capsule vs ExpressiveUI M3 Vibrant Toolbar)

    @ViewBuilder
    private func bottomActionToolbar(palette: LGMaterialYouPalette, colors: ExpressiveColors) -> some View {
        let toolbarR: CGFloat = 10.0 + 18.0 * CGFloat(min(max(model.interfaceRoundness, 0.0), 1.0))
        if model.usesGlassMaterial {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    glassToolbarIcon("clock.arrow.circlepath", colors: colors) {
                        hapticLight()
                        onOpenDemoHistory()
                    }
                    glassToolbarIcon("app.badge.sparkles", colors: colors) {
                        hapticLight()
                        onSwitchAppIcon { msg in
                            Task { await snackbars.showSnackbar(LocalizedStringKey(msg)) }
                        }
                    }
                    glassToolbarIcon("arrow.counterclockwise", colors: colors) {
                        hapticMedium()
                        LGConfig.sharedInstance().resetToDefaults()
                        model.syncFromConfig()
                        Task { await snackbars.showSnackbar("Настройки сброшены") }
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 56)
                .background {
                    LGNativeGlassSurface(
                        topLeft: toolbarR, topRight: toolbarR, bottomRight: toolbarR, bottomLeft: toolbarR,
                        interactive: true,
                        glassTint: palette.primary.withAlphaComponent(0.16),
                        outlineColor: UIColor(white: 1.0, alpha: 0.60)
                    )
                }

                Button {
                    hapticLight()
                    onDismiss()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(colors.primary)
                        .frame(width: 56, height: 56)
                        .background {
                            LGNativeGlassSurface(
                                topLeft: toolbarR, topRight: toolbarR, bottomRight: toolbarR, bottomLeft: toolbarR,
                                interactive: true,
                                glassTint: palette.primary.withAlphaComponent(0.28),
                                outlineColor: UIColor(white: 1.0, alpha: 0.78)
                            )
                        }
                }
                .buttonStyle(.plain)
            }
        } else {
            ExpressiveFloatingToolbar(
                expanded: true,
                variant: .vibrant,
                fab: ExpressiveToolbarFAB(
                    systemImage: "checkmark",
                    label: "Готово",
                    action: onDismiss
                ),
                items: [
                    ExpressiveToolbarItem(
                        systemImage: "clock.arrow.circlepath",
                        label: "Демо правок"
                    ) {
                        hapticLight()
                        onOpenDemoHistory()
                    },
                    ExpressiveToolbarItem(
                        systemImage: "app.badge.sparkles",
                        label: "Иконка приложения"
                    ) {
                        hapticLight()
                        onSwitchAppIcon { msg in
                            Task { await snackbars.showSnackbar(LocalizedStringKey(msg)) }
                        }
                    },
                    ExpressiveToolbarItem(
                        systemImage: "arrow.counterclockwise",
                        label: "Сброс настроек"
                    ) {
                        hapticMedium()
                        LGConfig.sharedInstance().resetToDefaults()
                        model.syncFromConfig()
                        Task { await snackbars.showSnackbar("Настройки M3 Expressive сброшены") }
                    }
                ]
            )
        }
    }

    private func glassToolbarIcon(_ systemName: String, colors: ExpressiveColors, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(colors.onSurface)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func statCard(value: String, label: String, fill: Color, fg: Color, palette: LGMaterialYouPalette) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 20, weight: .black, design: .rounded))
                .foregroundStyle(model.usesGlassMaterial ? Color(uiColor: palette.onSurface) : fg)
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle((model.usesGlassMaterial ? Color(uiColor: palette.onSurfaceVariant) : fg).opacity(0.85))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background {
            if model.usesGlassMaterial {
                LGNativeGlassSurface(
                    topLeft: 16, topRight: 16, bottomRight: 16, bottomLeft: 16,
                    interactive: false,
                    glassTint: nil
                )
            } else {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(fill)
            }
        }
    }

    private func rowLabel(title: String, subtitle: String, colors: ExpressiveColors) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(colors.onSurface)
            Text(subtitle)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(colors.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func hapticLight() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func hapticMedium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}

// MARK: - Material 3 / Liquid Glass Adaptive Edit History Bottom Sheet View

private struct LGRevisionItem: Identifiable {
    let id: Int
    let badgeTitle: String
    let timestampText: String
    let text: String
    let previousText: String?
    let isOriginal: Bool
    let isLatest: Bool
}

private struct LGExpressiveEditHistoryView: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var snackbars = ExpressiveSnackbarHostState()

    let messageId: Int32
    let peerKey: String
    let currentText: String?
    let onDismiss: () -> Void

    private var items: [LGRevisionItem] {
        let vault = LGMessageVault.sharedInstance()
        let revs = vault.revisions(messageId: messageId, peerKey: peerKey)
        let df = DateFormatter()
        df.dateFormat = "dd.MM.yyyy · HH:mm:ss"

        if revs.isEmpty {
            let fallback = (currentText?.isEmpty == false)
                ? currentText!
                : "Текст сохранён до перехвата правок."
            return [
                LGRevisionItem(
                    id: 0,
                    badgeTitle: "Текущая версия",
                    timestampText: df.string(from: Date()),
                    text: fallback,
                    previousText: nil,
                    isOriginal: true,
                    isLatest: true
                )
            ]
        }

        return revs.enumerated().map { idx, rev in
            let isFirst = (idx == 0)
            let isLast = (idx == revs.count - 1)
            let title: String
            if isFirst {
                title = "Оригинал (Версия #1)"
            } else if isLast {
                title = "Текущая (Версия #\(idx + 1))"
            } else {
                title = "Правка #\(idx)"
            }
            let prev = idx > 0 ? revs[idx - 1].text : nil
            return LGRevisionItem(
                id: idx,
                badgeTitle: title,
                timestampText: df.string(from: Date(timeIntervalSince1970: rev.capturedAt)),
                text: rev.text,
                previousText: prev,
                isOriginal: isFirst,
                isLatest: isLast
            )
        }
    }

    var body: some View {
        let cfg = LGConfig.sharedInstance()
        let usesGlass = (cfg.visualMode.rawValue != 2)
        let usesM3Shapes = (cfg.visualMode.rawValue != 1)
        let theme = LGM3ThemeSnapshot.resolve(isDark: colorScheme == .dark)
        let p = theme.palette
        let c = theme.expressive
        let isDeleted = LGMessageVault.sharedInstance().isDeletedAnyScope(messageId: messageId)
        let list = items

        ZStack {
            if usesGlass {
                LinearGradient(
                    colors: [
                        c.primary.opacity(p.isDark ? 0.30 : 0.20),
                        Color(uiColor: p.surface),
                        c.tertiaryContainer.opacity(0.35)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
            } else {
                Color(uiColor: p.surface)
                    .ignoresSafeArea()
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        ZStack {
                            ExpressiveMaterialShapes.cookie9Sided
                                .fill(c.primaryContainer)
                                .frame(width: 48, height: 48)
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(c.onPrimaryContainer)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("История изменений")
                                .font(.system(size: 21, weight: .black, design: .rounded))
                                .foregroundStyle(c.onSurface)

                            HStack(spacing: 6) {
                                Text("ID #\(messageId)")
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(c.onSecondaryContainer)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(c.secondaryContainer, in: Capsule())

                                if isDeleted {
                                    Text("🗑 Удалено у автора")
                                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                        .foregroundStyle(Color(uiColor: p.onErrorContainer))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color(uiColor: p.errorContainer), in: Capsule())
                                } else {
                                    Text("Версий: \(list.count)")
                                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                        .foregroundStyle(c.onTertiaryContainer)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(c.tertiaryContainer, in: Capsule())
                                }
                            }
                        }

                        Spacer(minLength: 0)

                        Button("Закрыть") {
                            onDismiss()
                        }
                        .buttonStyle(.expressive(.tonal, size: .extraSmall))
                    }
                    .padding(.bottom, 4)

                    VStack(spacing: usesM3Shapes ? 2 : 8) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { idx, item in
                            let slot: LGM3TileSlot = {
                                if list.count == 1 { return .single }
                                if idx == 0 { return .top }
                                if idx == list.count - 1 { return .bottom }
                                return .middle
                            }()

                            revisionTile(item: item, slot: slot, usesGlass: usesGlass, usesM3Shapes: usesM3Shapes, palette: p, colors: c)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 48)
            }
        }
        .expressiveSnackbarHost(snackbars)
        .expressiveColors(c)
    }

    private func revisionTile(
        item: LGRevisionItem,
        slot: LGM3TileSlot,
        usesGlass: Bool,
        usesM3Shapes: Bool,
        palette: LGMaterialYouPalette,
        colors: ExpressiveColors
    ) -> some View {
        let removedWords = computeRemovedWords(old: item.previousText, new: item.text)
        let r = slot.radii(useM3Asymmetric: usesM3Shapes)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    (item.isOriginal ? ExpressiveMaterialShapes.sunny : ExpressiveMaterialShapes.cookie12Sided)
                        .fill(item.isOriginal ? colors.primary : colors.tertiaryContainer)
                        .frame(width: 18, height: 18)

                    Text(item.badgeTitle)
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(item.isOriginal ? colors.primary : colors.onSurface)
                }

                Spacer()

                Text(item.timestampText)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(colors.onSurfaceVariant)
            }

            if !removedWords.isEmpty {
                HStack(spacing: 6) {
                    Text("Удалено:")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color(uiColor: palette.onErrorContainer))
                    Text(removedWords.joined(separator: " "))
                        .font(.system(size: 12.5, weight: .medium))
                        .strikethrough(true, color: Color(uiColor: palette.onErrorContainer))
                        .foregroundStyle(Color(uiColor: palette.onErrorContainer))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(uiColor: palette.errorContainer), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            buildHighlightedDiffText(old: item.previousText, new: item.text, colors: colors)
                .font(.system(size: 15, weight: .regular))
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button {
                    UIPasteboard.general.string = item.text
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    Task { await snackbars.showSnackbar("Текст версии скопирован") }
                } label: {
                    Label("Копировать", systemImage: "doc.on.doc")
                }
                .buttonStyle(.expressive(.tonal, size: .extraSmall))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if usesGlass {
                LGNativeGlassSurface(
                    topLeft: r.tl, topRight: r.tr, bottomRight: r.br, bottomLeft: r.bl,
                    interactive: false,
                    glassTint: nil
                )
            } else {
                slot.shape(useM3Asymmetric: true).fill(colors.surfaceContainerLow)
            }
        }
    }

    private func computeRemovedWords(old: String?, new: String) -> [String] {
        guard let old = old, !old.isEmpty, old != new else { return [] }
        let oldWords = old.split(whereSeparator: \.isWhitespace).map(String.init)
        let newSet = Set(new.split(whereSeparator: \.isWhitespace).map(String.init))
        return oldWords.filter { !newSet.contains($0) }
    }

    private func buildHighlightedDiffText(old: String?, new: String, colors: ExpressiveColors) -> Text {
        guard let old = old, !old.isEmpty, old != new else {
            return Text(new).foregroundColor(colors.onSurface)
        }
        let oldSet = Set(old.split(whereSeparator: \.isWhitespace).map(String.init))
        let tokens = new.split(whereSeparator: \.isWhitespace).map(String.init)
        var combined = Text("")
        for (idx, word) in tokens.enumerated() {
            let sep = (idx == tokens.count - 1) ? "" : " "
            if !oldSet.contains(word) {
                combined = combined + Text(word + sep)
                    .bold()
                    .foregroundColor(colors.primary)
            } else {
                combined = combined + Text(word + sep)
                    .foregroundColor(colors.onSurface)
            }
        }
        return combined
    }
}

// MARK: - Launch Snackbar View

private struct LGLaunchSnackbarBanner: View {
    @Environment(\.colorScheme) private var colorScheme
    let onOpenStudio: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let theme = LGM3ThemeSnapshot.resolve(isDark: colorScheme == .dark)
        ExpressiveSnackbar(
            message: "LiquidGram · Кнопка в Настройках под «Мой профиль»",
            actionLabel: "Открыть",
            withDismissAction: true,
            action: onOpenStudio,
            onDismiss: onDismiss
        )
        .expressiveColors(theme.expressive)
        .padding(.horizontal, 12)
    }
}

// MARK: - Objective-C Factory Bridge

@objc(LGExpressiveHostingFactory)
public final class LGExpressiveHostingFactory: NSObject {

    @objc(makeStudioControllerWithOnDismiss:onOpenDemoHistory:)
    public static func makeStudioController(
        onDismiss: @escaping () -> Void,
        onOpenDemoHistory: @escaping (UIViewController) -> Void
    ) -> UIViewController {
        let box = WeakControllerBox()
        let rootView = LGExpressiveStudioView(
            onDismiss: onDismiss,
            onOpenDemoHistory: {
                if let vc = box.controller {
                    onOpenDemoHistory(vc)
                }
            },
            onSwitchAppIcon: { report in
                guard UIApplication.shared.supportsAlternateIcons else {
                    report("Иконка LiquidGram уже встроена как основная в IPA")
                    return
                }
                let nextIcon: String? = (UIApplication.shared.alternateIconName == "LiquidGramIcon") ? nil : "LiquidGramIcon"
                UIApplication.shared.setAlternateIconName(nextIcon) { err in
                    DispatchQueue.main.async {
                        if err == nil {
                            report(nextIcon != nil ? "Активирована иконка LiquidGram" : "Восстановлена стандартная иконка")
                        } else {
                            report("Иконка LiquidGram уже установлена в CFBundleIcons")
                        }
                    }
                }
            }
        )
        let host = UIHostingController(rootView: rootView)
        host.view.backgroundColor = .clear
        box.controller = host
        return host
    }

    @objc(makeEditHistoryControllerForMessageId:peerKey:currentText:onDismiss:)
    public static func makeEditHistoryController(
        forMessageId messageId: Int32,
        peerKey: String,
        currentText: String?,
        onDismiss: @escaping () -> Void
    ) -> UIViewController {
        let view = LGExpressiveEditHistoryView(
            messageId: messageId,
            peerKey: peerKey,
            currentText: currentText,
            onDismiss: onDismiss
        )
        let host = UIHostingController(rootView: view)
        host.view.backgroundColor = .clear
        return host
    }

    @objc(makeLaunchSnackbarViewWithOnOpenStudio:onDismiss:)
    public static func makeLaunchSnackbarView(
        onOpenStudio: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) -> UIView {
        let banner = LGLaunchSnackbarBanner(onOpenStudio: onOpenStudio, onDismiss: onDismiss)
        let host = UIHostingController(rootView: banner)
        host.view.backgroundColor = .clear
        return LGSnackbarHostingView(hostingController: host)
    }
}

private final class LGSnackbarHostingView: UIView {
    private let hostingController: UIViewController

    init(hostingController: UIViewController) {
        self.hostingController = hostingController
        super.init(frame: .zero)
        self.backgroundColor = .clear
        let hv = hostingController.view!
        hv.backgroundColor = .clear
        hv.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hv)
        NSLayoutConstraint.activate([
            hv.topAnchor.constraint(equalTo: topAnchor),
            hv.leadingAnchor.constraint(equalTo: leadingAnchor),
            hv.trailingAnchor.constraint(equalTo: trailingAnchor),
            hv.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private final class WeakControllerBox {
    weak var controller: UIViewController?
}
