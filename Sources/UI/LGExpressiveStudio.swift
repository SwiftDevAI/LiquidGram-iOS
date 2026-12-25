import SwiftUI
import UIKit
import ExpressiveUI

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

    var shape: LGVariableCornerRect {
        let outer: CGFloat = 24
        let inner: CGFloat = 6
        switch self {
        case .single: return LGVariableCornerRect(topLeft: outer, topRight: outer, bottomRight: outer, bottomLeft: outer)
        case .top:    return LGVariableCornerRect(topLeft: outer, topRight: outer, bottomRight: inner, bottomLeft: inner)
        case .middle: return LGVariableCornerRect(topLeft: inner, topRight: inner, bottomRight: inner, bottomLeft: inner)
        case .bottom: return LGVariableCornerRect(topLeft: inner, topRight: inner, bottomRight: outer, bottomLeft: outer)
        }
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

// MARK: - Main ExpressiveUI LiquidGram Studio View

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
            Color(uiColor: p.surface)
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    heroHeaderCard(palette: p, colors: c)
                    liveGroupedChatPreview(palette: p, colors: c)

                    sectionHeader("ВИЗУАЛЬНЫЙ ДВИЖОК M3 EXPRESSIVE", colors: c)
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
        .expressiveFloatingToolbar(alignment: .bottomTrailing) {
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
        .overlay(alignment: .bottom) {
            ExpressiveSnackbarHost(snackbars)
                .padding(.horizontal, 16)
                .padding(.bottom, 92)
        }
        .expressiveColors(c)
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

    // MARK: - Section Header

    private func sectionHeader(_ text: String, colors: ExpressiveColors) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .tracking(0.8)
            .foregroundStyle(colors.primary)
            .padding(.leading, 8)
            .padding(.bottom, -10)
    }

    // MARK: - Grouped Tile Container (Android 16 M3 Expressive 24pt / 6pt Containment)

    private func m3Tile<Content: View>(
        slot: LGM3TileSlot,
        fill: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .padding(.horizontal, 18)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: slot.shape)
    }

    // MARK: - 1. Hero Header Card with 35-Shape ExpressiveMaterialShapes & Contained Loading Emblem

    private func heroHeaderCard(palette: LGMaterialYouPalette, colors: ExpressiveColors) -> some View {
        let currentHero = Self.heroShapes[heroShapeIndex % Self.heroShapes.count]

        return HStack(spacing: 16) {
            Button {
                hapticLight()
                withAnimation(ExpressiveMotion.fastSpatial) {
                    heroShapeIndex = (heroShapeIndex + 1) % Self.heroShapes.count
                }
            } label: {
                ZStack {
                    currentHero.polygon
                        .fill(colors.primary)
                        .frame(width: 60, height: 60)
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(colors.onPrimary)
                }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("LiquidGram")
                        .font(.system(size: 26, weight: .black, design: .rounded))
                        .foregroundStyle(colors.onPrimaryContainer)

                    Text("M3E")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .foregroundStyle(colors.onTertiaryContainer)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(colors.tertiaryContainer, in: Capsule())
                }

                Text("Material 3 Expressive × iOS 27 Glass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(colors.onPrimaryContainer.opacity(0.84))

                Text("Нажми на фигуру (\(currentHero.label)) · ExpressiveUI")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(colors.onPrimaryContainer.opacity(0.68))
            }

            Spacer(minLength: 0)

            ExpressiveLoadingIndicator(contained: false)
                .scaleEffect(0.82)
        }
        .padding(18)
        .background(colors.primaryContainer, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    // MARK: - 2. Live Grouped Chat Preview (Asymmetric 24pt / 6pt Bubbles + M3 Chips)

    private func liveGroupedChatPreview(palette: LGMaterialYouPalette, colors: ExpressiveColors) -> some View {
        let R = CGFloat(model.bubbleCornerRadius)
        let r: CGFloat = model.expressiveAsymmetricCorners ? 6 : R
        let isPureGlass = (model.visualModeRaw == 1)
        let isPureM3 = (model.visualModeRaw == 2)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Живой предпросмотр чата", systemImage: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(colors.onSurfaceVariant)
                Spacer()
                Text(model.expressiveAsymmetricCorners ? "Углы \(Int(R))/\(Int(r))pt" : "Углы \(Int(R))pt")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(colors.primary)
            }

            ZStack {
                // Wallpaper backdrop to showcase difference between opaque M3 tonal & clear iOS 27 Liquid Glass
                LinearGradient(
                    colors: [
                        colors.primary.opacity(palette.isDark ? 0.34 : 0.24),
                        colors.tertiaryContainer.opacity(palette.isDark ? 0.45 : 0.55),
                        colors.surfaceContainerHighest
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay(alignment: .topTrailing) {
                    ExpressiveMaterialShapes.clover8Leaf
                        .fill(colors.primary.opacity(0.16))
                        .frame(width: 110, height: 110)
                        .offset(x: 18, y: -18)
                }
                .overlay(alignment: .bottomLeading) {
                    ExpressiveMaterialShapes.sunny
                        .fill(colors.tertiaryContainer.opacity(0.38))
                        .frame(width: 96, height: 96)
                        .offset(x: -16, y: 20)
                }

                VStack(spacing: 8) {
                    // Grouped Incoming Bubbles (2pt seam, 24pt outer / 6pt inner)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("Привет! Это сгруппированные пузыри M3")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(colors.onSurface)
                            Spacer(minLength: 4)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .frame(maxWidth: 268, alignment: .leading)
                        .background {
                            let shape = LGVariableCornerRect(topLeft: R, topRight: R, bottomRight: R, bottomLeft: r)
                            if isPureM3 {
                                shape.fill(colors.surfaceContainerHigh)
                                    .overlay(shape.stroke(colors.outlineVariant.opacity(0.45), lineWidth: 1))
                            } else {
                                shape.fill(.ultraThinMaterial)
                                    .overlay(shape.fill(colors.surfaceContainerHigh.opacity(model.glassDensity * 0.42)))
                                    .overlay(shape.stroke(Color.white.opacity(palette.isDark ? 0.28 : 0.62), lineWidth: 0.9))
                            }
                        }

                        HStack(spacing: 8) {
                            Text("Собеседник удалил, но сообщение цело!")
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
                        .frame(maxWidth: 288, alignment: .leading)
                        .background {
                            let shape = LGVariableCornerRect(topLeft: r, topRight: R, bottomRight: R, bottomLeft: R)
                            if isPureM3 {
                                shape.fill(colors.surfaceContainerHigh)
                                    .overlay(shape.stroke(colors.outlineVariant.opacity(0.45), lineWidth: 1))
                            } else {
                                shape.fill(.ultraThinMaterial)
                                    .overlay(shape.fill(colors.surfaceContainerHigh.opacity(model.glassDensity * 0.42)))
                                    .overlay(shape.stroke(Color.white.opacity(palette.isDark ? 0.28 : 0.62), lineWidth: 0.9))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // Outgoing M3 Expressive Tonal Container Bubble (primaryContainer + onPrimaryContainer)
                    HStack(spacing: 8) {
                        Text("Настоящий контейнер M3 Expressive")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(isPureGlass ? colors.onSurface : colors.onPrimaryContainer)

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
                        let outTail: CGFloat = model.expressiveAsymmetricCorners ? 6 : R
                        let shape = LGVariableCornerRect(topLeft: R, topRight: R, bottomRight: outTail, bottomLeft: R)
                        if isPureGlass {
                            shape.fill(.ultraThinMaterial)
                                .overlay(shape.fill(colors.primary.opacity(model.glassDensity * 0.30)))
                                .overlay(shape.stroke(Color.white.opacity(0.45), lineWidth: 0.9))
                        } else {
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
        .background(colors.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .animation(ExpressiveMotion.fastSpatial, value: model.expressiveAsymmetricCorners)
        .animation(ExpressiveMotion.fastSpatial, value: model.bubbleCornerRadius)
        .animation(ExpressiveMotion.fastEffects, value: model.visualModeRaw)
    }

    // MARK: - 3. Visual Engine Group (ExpressiveConnectedButtonGroup + ExpressiveSwitch + ExpressiveSlider)

    private func visualEngineGroup(palette: LGMaterialYouPalette, colors: ExpressiveColors) -> some View {
        VStack(spacing: 2) {
            m3Tile(slot: .top, fill: colors.surfaceContainerLow) {
                Toggle(isOn: $model.customUIEnabled) {
                    rowLabel(
                        title: "Кастомный интерфейс M3 × Glass",
                        subtitle: "Включает тональные пузыри Material 3 и оптическое стекло",
                        colors: colors
                    )
                }
                .toggleStyle(.expressive)
            }

            m3Tile(slot: .middle, fill: colors.surfaceContainerLow) {
                VStack(alignment: .leading, spacing: 12) {
                    rowLabel(
                        title: "Режим рендеринга чата",
                        subtitle: "Гибрид чередует стекло и M3 · Material 3 делает оба пузыря тональными",
                        colors: colors
                    )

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

            m3Tile(slot: .middle, fill: colors.surfaceContainerLow) {
                Toggle(isOn: $model.expressiveAsymmetricCorners) {
                    rowLabel(
                        title: "Асимметричная группировка пузырей",
                        subtitle: "Внешние углы \(Int(model.bubbleCornerRadius))pt и внутренние стыки 6pt как в Google Messages",
                        colors: colors
                    )
                }
                .toggleStyle(.expressive)
            }

            m3Tile(slot: .middle, fill: colors.surfaceContainerLow) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Радиус пузырей (M3 Shape)")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(colors.onSurface)
                        Spacer()
                        Text("\(Int(model.bubbleCornerRadius)) pt")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(colors.primary)
                    }
                    ExpressiveSlider(value: $model.bubbleCornerRadius, in: 14...28, step: 2)
                }
            }

            m3Tile(slot: .middle, fill: colors.surfaceContainerLow) {
                Toggle(isOn: $model.clearCrystalLens) {
                    rowLabel(
                        title: "Кристальная линза iOS 27 (.clear)",
                        subtitle: "Чистое преломление UIGlassEffect без мутного матового блюра",
                        colors: colors
                    )
                }
                .toggleStyle(.expressive)
            }

            m3Tile(slot: .bottom, fill: colors.surfaceContainerLow) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Плотность тона стекла")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(colors.onSurface)
                        Spacer()
                        Text("\(Int(model.glassDensity * 100))%")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(colors.primary)
                    }
                    ExpressiveSlider(value: $model.glassDensity, in: 0.15...0.90)
                }
            }
        }
    }

    // MARK: - 4. OkLCh Material You Palette Group

    private func monetPaletteGroup(palette: LGMaterialYouPalette, colors: ExpressiveColors) -> some View {
        VStack(spacing: 2) {
            m3Tile(slot: .top, fill: colors.surfaceContainerLow) {
                Toggle(isOn: $model.extractSeedFromWallpaper) {
                    rowLabel(
                        title: "Динамический Monet из обоев чата",
                        subtitle: "Автоматически строит OkLCh-палитру из доминантного тона обоев",
                        colors: colors
                    )
                }
                .toggleStyle(.expressive)
            }

            m3Tile(slot: .middle, fill: colors.surfaceContainerLow) {
                VStack(alignment: .leading, spacing: 12) {
                    rowLabel(
                        title: "Базовый оттенок Material 3 Seed",
                        subtitle: "Активный акцент морфится в 12-лепестковый Cookie",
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
                                    if isSelected {
                                        ExpressiveMaterialShapes.cookie12Sided
                                            .fill(preset.color)
                                            .frame(width: 46, height: 46)
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 15, weight: .black))
                                            .foregroundStyle(.white)
                                    } else {
                                        Circle()
                                            .fill(preset.color)
                                            .frame(width: 38, height: 38)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Live OkLCh tonal token preview bar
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

            m3Tile(slot: .bottom, fill: colors.surfaceContainerLow) {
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
                    ExpressiveSlider(value: $model.chromaBoost, in: 0.60...1.50)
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
        VStack(spacing: 2) {
            m3Tile(slot: .top, fill: colors.surfaceContainerLow) {
                Toggle(isOn: $model.antiDeleteEnabled) {
                    rowLabel(
                        title: "Сохранять удалённые (Anti-Delete)",
                        subtitle: "Перехват TL updateDeleteMessages без рассинхрона PTS очереди",
                        colors: colors
                    )
                }
                .toggleStyle(.expressive)
            }

            m3Tile(slot: .middle, fill: colors.surfaceContainerLow) {
                Toggle(isOn: $model.editHistoryEnabled) {
                    rowLabel(
                        title: "История изменений (Anti-Edit)",
                        subtitle: "Запись всех ревизий текста в SQLite WAL + подсветка Diff",
                        colors: colors
                    )
                }
                .toggleStyle(.expressive)
            }

            m3Tile(slot: .bottom, fill: colors.surfaceContainerLow) {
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
                            fg: Color(uiColor: palette.onErrorContainer)
                        )
                        statCard(
                            value: "\(model.trackedEditedCount)",
                            label: "Изменено",
                            fill: colors.tertiaryContainer,
                            fg: colors.onTertiaryContainer
                        )
                        statCard(
                            value: "\(model.totalRevisionsCount)",
                            label: "Версий",
                            fill: colors.secondaryContainer,
                            fg: colors.onSecondaryContainer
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

    private func statCard(value: String, label: String, fill: Color, fg: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 20, weight: .black, design: .rounded))
                .foregroundStyle(fg)
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(fg.opacity(0.82))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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

// MARK: - Material 3 Expressive Edit History Bottom Sheet View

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
        let theme = LGM3ThemeSnapshot.resolve(isDark: colorScheme == .dark)
        let p = theme.palette
        let c = theme.expressive
        let isDeleted = LGMessageVault.sharedInstance().isDeletedAnyScope(messageId: messageId)
        let list = items

        ZStack {
            Color(uiColor: p.surface)
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    // Header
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

                    // Grouped M3 Expressive Revision Timeline
                    VStack(spacing: 2) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { idx, item in
                            let slot: LGM3TileSlot = {
                                if list.count == 1 { return .single }
                                if idx == 0 { return .top }
                                if idx == list.count - 1 { return .bottom }
                                return .middle
                            }()

                            revisionTile(item: item, slot: slot, palette: p, colors: c)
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
        palette: LGMaterialYouPalette,
        colors: ExpressiveColors
    ) -> some View {
        let removedWords = computeRemovedWords(old: item.previousText, new: item.text)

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
        .background(colors.surfaceContainerLow, in: slot.shape)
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

// MARK: - Material 3 Expressive Launch Snackbar View

private struct LGLaunchSnackbarBanner: View {
    @Environment(\.colorScheme) private var colorScheme
    let onOpenStudio: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let theme = LGM3ThemeSnapshot.resolve(isDark: colorScheme == .dark)
        ExpressiveSnackbar(
            message: "LiquidGram M3 · Зажми вкладку «Настройки»",
            actionLabel: "Студия",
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
