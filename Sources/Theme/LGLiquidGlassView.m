#import "LGLiquidGlassView.h"
#import "LGMaterialYouPalette.h"
#import "../Core/LGConfig.h"
#import <objc/message.h>
#include <math.h>

static UIBezierPath *lg_variableRoundedRectPath(CGRect rect, CGFloat tl, CGFloat tr, CGFloat br, CGFloat bl) {
    CGFloat minSide = fmin(rect.size.width, rect.size.height);
    if (minSide <= 0.0) {
        return [UIBezierPath bezierPathWithRect:rect];
    }
    CGFloat maxR = minSide * 0.5;
    tl = fmin(fmax(tl, 0.0), maxR);
    tr = fmin(fmax(tr, 0.0), maxR);
    br = fmin(fmax(br, 0.0), maxR);
    bl = fmin(fmax(bl, 0.0), maxR);

    CGFloat minX = CGRectGetMinX(rect), maxX = CGRectGetMaxX(rect);
    CGFloat minY = CGRectGetMinY(rect), maxY = CGRectGetMaxY(rect);

    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(minX + tl, minY)];
    [path addLineToPoint:CGPointMake(maxX - tr, minY)];
    if (tr > 0.0) {
        [path addArcWithCenter:CGPointMake(maxX - tr, minY + tr) radius:tr startAngle:(CGFloat)(-M_PI_2) endAngle:0.0 clockwise:YES];
    }
    [path addLineToPoint:CGPointMake(maxX, maxY - br)];
    if (br > 0.0) {
        [path addArcWithCenter:CGPointMake(maxX - br, maxY - br) radius:br startAngle:0.0 endAngle:(CGFloat)(M_PI_2) clockwise:YES];
    }
    [path addLineToPoint:CGPointMake(minX + bl, maxY)];
    if (bl > 0.0) {
        [path addArcWithCenter:CGPointMake(minX + bl, maxY - bl) radius:bl startAngle:(CGFloat)(M_PI_2) endAngle:(CGFloat)M_PI clockwise:YES];
    }
    [path addLineToPoint:CGPointMake(minX, minY + tl)];
    if (tl > 0.0) {
        [path addArcWithCenter:CGPointMake(minX + tl, minY + tl) radius:tl startAngle:(CGFloat)M_PI endAngle:(CGFloat)(3.0 * M_PI_2) clockwise:YES];
    }
    [path closePath];
    return path;
}

/**
 * Applies native iOS 26/27 UICornerConfiguration to a UIView / UIVisualEffectView so UIGlassEffect
 * shapes per-corner radii natively in WindowServer WITHOUT layer.mask (preserving 100% live backdrop refraction!).
 */
static BOOL lg_applyNativeCornerConfiguration(UIView *targetView, CGFloat tl, CGFloat tr, CGFloat br, CGFloat bl) {
    if (!targetView) return NO;
    static Class sRadiusCls = Nil;
    static Class sConfigCls = Nil;
    static SEL sFixedRadiusSel = NULL;
    static SEL sPerCornerConfigSel = NULL;
    static SEL sSetConfigSel = NULL;
    static BOOL sChecked = NO;
    static BOOL sAvailable = NO;

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sRadiusCls = NSClassFromString(@"UICornerRadius");
        sConfigCls = NSClassFromString(@"UICornerConfiguration");
        sFixedRadiusSel = NSSelectorFromString(@"fixedRadius:");
        sPerCornerConfigSel = NSSelectorFromString(@"configurationWithTopLeftRadius:topRightRadius:bottomLeftRadius:bottomRightRadius:");
        sSetConfigSel = NSSelectorFromString(@"setCornerConfiguration:");
        sChecked = YES;
        if (sRadiusCls && sConfigCls &&
            [sRadiusCls respondsToSelector:sFixedRadiusSel] &&
            [sConfigCls respondsToSelector:sPerCornerConfigSel]) {
            sAvailable = YES;
        }
    });

    if (!sChecked || !sAvailable || ![targetView respondsToSelector:sSetConfigSel]) {
        return NO;
    }

    id (*makeRad)(id, SEL, CGFloat) = (id (*)(id, SEL, CGFloat))objc_msgSend;
    id rTL = makeRad(sRadiusCls, sFixedRadiusSel, fmax(0.0, tl));
    id rTR = makeRad(sRadiusCls, sFixedRadiusSel, fmax(0.0, tr));
    id rBL = makeRad(sRadiusCls, sFixedRadiusSel, fmax(0.0, bl));
    id rBR = makeRad(sRadiusCls, sFixedRadiusSel, fmax(0.0, br));
    if (!rTL || !rTR || !rBL || !rBR) return NO;

    id (*makeCfg)(id, SEL, id, id, id, id) = (id (*)(id, SEL, id, id, id, id))objc_msgSend;
    id cfg = makeCfg(sConfigCls, sPerCornerConfigSel, rTL, rTR, rBL, rBR);
    if (!cfg) return NO;

    ((void (*)(id, SEL, id))objc_msgSend)(targetView, sSetConfigSel, cfg);
    return YES;
}

@interface LGLiquidGlassView ()
@property (nonatomic, assign) BOOL usingNativeiOS26Glass;
@property (nonatomic, strong) UIVisualEffectView *effectView;
// Genuine Material 3 Expressive opaque tonal container surface & subtle keyline
@property (nonatomic, strong) UIView *m3TonalSurfaceView;
@property (nonatomic, strong) CAShapeLayer *m3TonalMaskLayer;
@property (nonatomic, strong) CAShapeLayer *m3OutlineStrokeLayer;
@property (nonatomic, assign) BOOL hasAsymmetricCorners;
@property (nonatomic, assign) CGFloat radiusTL;
@property (nonatomic, assign) CGFloat radiusTR;
@property (nonatomic, assign) CGFloat radiusBR;
@property (nonatomic, assign) CGFloat radiusBL;
@property (nonatomic, assign) CGFloat appliedNativeTL;
@property (nonatomic, assign) CGFloat appliedNativeTR;
@property (nonatomic, assign) CGFloat appliedNativeBR;
@property (nonatomic, assign) CGFloat appliedNativeBL;
@property (nonatomic, assign) BOOL hasAppliedNativeCorners;
// Legacy fallback layers (iOS 16-18 glass mode only)
@property (nonatomic, strong, nullable) UIView *legacyTonalOverlayView;
@property (nonatomic, strong, nullable) CAGradientLayer *legacySheenLayer;
@property (nonatomic, strong, readwrite) UIView *contentView;
@end

@implementation LGLiquidGlassView

+ (nullable UIVisualEffect *)makeNativeGlassEffectWithClearStyle:(BOOL)useClear
                                                       tintColor:(nullable UIColor *)tintColor
                                                     interactive:(BOOL)interactive {
    Class glassCls = NSClassFromString(@"UIGlassEffect");
    if (!glassCls) return nil;

    id effect = nil;
    SEL styleSel = NSSelectorFromString(@"effectWithStyle:");
    // UIGlassEffectStyleRegular = 0, UIGlassEffectStyleClear = 1
    NSInteger styleVal = useClear ? 1 : 0;
    if ([glassCls respondsToSelector:styleSel]) {
        effect = ((id (*)(id, SEL, NSInteger))objc_msgSend)(glassCls, styleSel, styleVal);
    } else {
        effect = [[glassCls alloc] init];
    }
    if (!effect) return nil;

    SEL setTintSel = NSSelectorFromString(@"setTintColor:");
    if ([effect respondsToSelector:setTintSel]) {
        ((void (*)(id, SEL, UIColor * _Nullable))objc_msgSend)(effect, setTintSel, tintColor);
    }

    SEL setInteractiveSel = NSSelectorFromString(@"setInteractive:");
    SEL setIsInteractiveSel = NSSelectorFromString(@"setIsInteractive:");
    if ([effect respondsToSelector:setInteractiveSel]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(effect, setInteractiveSel, interactive);
    } else if ([effect respondsToSelector:setIsInteractiveSel]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(effect, setIsInteractiveSel, interactive);
    }

    return (UIVisualEffect *)effect;
}

+ (BOOL)applyCornerConfigurationToView:(UIView *)targetView
                               topLeft:(CGFloat)tl
                              topRight:(CGFloat)tr
                           bottomRight:(CGFloat)br
                            bottomLeft:(CGFloat)bl {
    return lg_applyNativeCornerConfiguration(targetView, tl, tr, br, bl);
}

+ (UIView *)glassFluidContainerWithSpacing:(CGFloat)spacing {
    Class containerCls = NSClassFromString(@"UIGlassContainerEffect");
    if (containerCls) {
        id containerEffect = [[containerCls alloc] init];
        SEL spacingSel = NSSelectorFromString(@"setSpacing:");
        if ([containerEffect respondsToSelector:spacingSel]) {
            ((void (*)(id, SEL, CGFloat))objc_msgSend)(containerEffect, spacingSel, spacing);
        }
        UIVisualEffectView *vev = [[UIVisualEffectView alloc] initWithEffect:(UIVisualEffect *)containerEffect];
        vev.backgroundColor = [UIColor clearColor];
        return vev;
    }
    UIView *fallback = [[UIView alloc] init];
    fallback.backgroundColor = [UIColor clearColor];
    return fallback;
}

- (instancetype)initWithRole:(LGSurfaceRole)role cornerRadius:(CGFloat)cornerRadius {
    BOOL defaultInteractive = (role == LGSurfaceRoleHybridPill);
    return [self initWithRole:role cornerRadius:cornerRadius interactive:defaultInteractive];
}

- (instancetype)initWithRole:(LGSurfaceRole)role cornerRadius:(CGFloat)cornerRadius interactive:(BOOL)interactive {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _role = role;
        _cornerRadius = cornerRadius;
        _radiusTL = cornerRadius;
        _radiusTR = cornerRadius;
        _radiusBR = cornerRadius;
        _radiusBL = cornerRadius;
        _hasAsymmetricCorners = NO;
        _allowsInteractiveFlex = interactive;
        [self setupHierarchy];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(refreshAppearance)
                                                     name:LGConfigDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (instancetype)initWithFrame:(CGRect)__unused frame {
    return [self initWithRole:LGSurfaceRoleLiquidChrome cornerRadius:24.0 interactive:NO];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setupHierarchy {
    _usingNativeiOS26Glass = [LGConfig supportsNativeiOS26LiquidGlass];
    self.backgroundColor = [UIColor clearColor];
    self.layer.cornerCurve = kCACornerCurveContinuous;
    // CRITICAL: NEVER set self.layer.mask! Masking an ancestor of UIVisualEffectView kills CABackdropLayer / UIGlassEffect!
    self.layer.mask = nil;

    // 1. Dedicated opaque Material 3 Expressive Tonal Container surface
    _m3TonalSurfaceView = [[UIView alloc] init];
    _m3TonalSurfaceView.userInteractionEnabled = NO;
    _m3TonalSurfaceView.layer.cornerCurve = kCACornerCurveContinuous;
    _m3TonalSurfaceView.hidden = YES;
    _m3TonalMaskLayer = [CAShapeLayer layer];
    [self addSubview:_m3TonalSurfaceView];

    // 2. Optical Liquid Glass backdrop (native iOS 26/27 UIGlassEffect or iOS 16-18 blur fallback)
    if (_usingNativeiOS26Glass) {
        UIVisualEffect *initialEffect = [LGLiquidGlassView makeNativeGlassEffectWithClearStyle:YES
                                                                                     tintColor:nil
                                                                                   interactive:_allowsInteractiveFlex];
        _effectView = [[UIVisualEffectView alloc] initWithEffect:initialEffect];
        _effectView.layer.cornerCurve = kCACornerCurveContinuous;
        _effectView.userInteractionEnabled = NO;
        [self addSubview:_effectView];
    } else {
        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
        _effectView = [[UIVisualEffectView alloc] initWithEffect:blur];
        _effectView.userInteractionEnabled = NO;
        _effectView.clipsToBounds = YES;
        _effectView.layer.cornerCurve = kCACornerCurveContinuous;
        [self addSubview:_effectView];

        _legacyTonalOverlayView = [[UIView alloc] init];
        _legacyTonalOverlayView.userInteractionEnabled = NO;
        [_effectView.contentView addSubview:_legacyTonalOverlayView];

        _legacySheenLayer = [CAGradientLayer layer];
        _legacySheenLayer.startPoint = CGPointMake(0.0, 0.0);
        _legacySheenLayer.endPoint = CGPointMake(1.0, 1.0);
        [_effectView.contentView.layer addSublayer:_legacySheenLayer];
    }

    // 3. Subtle 1pt Material 3 outlineVariant / specular glass rim stroke layer
    _m3OutlineStrokeLayer = [CAShapeLayer layer];
    _m3OutlineStrokeLayer.fillColor = [UIColor clearColor].CGColor;
    _m3OutlineStrokeLayer.lineWidth = 0.85;
    [self.layer addSublayer:_m3OutlineStrokeLayer];

    // 4. Foreground content container
    _contentView = [[UIView alloc] init];
    _contentView.backgroundColor = [UIColor clearColor];
    _contentView.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_contentView];

    [NSLayoutConstraint activateConstraints:@[
        [_contentView.topAnchor constraintEqualToAnchor:self.topAnchor],
        [_contentView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [_contentView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_contentView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor]
    ]];

    [self refreshAppearance];
}

- (void)setCornerRadius:(CGFloat)cornerRadius {
    _cornerRadius = cornerRadius;
    _radiusTL = cornerRadius;
    _radiusTR = cornerRadius;
    _radiusBR = cornerRadius;
    _radiusBL = cornerRadius;
    _hasAsymmetricCorners = NO;
    [self updateCornerGeometry];
}

- (void)setCornerRadiiTopLeft:(CGFloat)tl topRight:(CGFloat)tr bottomRight:(CGFloat)br bottomLeft:(CGFloat)bl {
    BOOL same = (fabs(tl - tr) < 0.2 && fabs(tr - br) < 0.2 && fabs(br - bl) < 0.2);
    _radiusTL = tl;
    _radiusTR = tr;
    _radiusBR = br;
    _radiusBL = bl;
    _cornerRadius = fmax(fmax(tl, tr), fmax(br, bl));
    _hasAsymmetricCorners = !same;
    [self updateCornerGeometry];
}

- (void)setRole:(LGSurfaceRole)role {
    if (_role == role) return;
    _role = role;
    [self refreshAppearance];
}

- (void)setAllowsInteractiveFlex:(BOOL)allowsInteractiveFlex {
    _allowsInteractiveFlex = allowsInteractiveFlex;
    [self refreshAppearance];
}

- (void)setCustomTonalFill:(nullable UIColor *)customTonalFill {
    _customTonalFill = customTonalFill;
    [self refreshAppearance];
}

- (void)setCustomGlassTint:(nullable UIColor *)customGlassTint {
    _customGlassTint = customGlassTint;
    [self refreshAppearance];
}

- (void)setCustomOutlineColor:(nullable UIColor *)customOutlineColor {
    _customOutlineColor = customOutlineColor;
    [self refreshAppearance];
}

- (void)traitCollectionDidChange:(nullable UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    [self refreshAppearance];
}

- (void)refreshAppearance {
    LGConfig *cfg = [LGConfig shared];
    LGMaterialYouPalette *palette = [LGMaterialYouPalette currentPaletteForTraitCollection:self.traitCollection];

    self.layer.mask = nil;

    // 1. Opaque Material 3 Expressive Tonal Container mode
    if (_role == LGSurfaceRoleMaterialTonal) {
        _effectView.hidden = YES;
        _m3TonalSurfaceView.hidden = NO;
        _m3TonalSurfaceView.backgroundColor = _customTonalFill ?: palette.primaryContainer;
        UIColor *stroke = _customOutlineColor ?: [palette.outlineVariant colorWithAlphaComponent:(palette.isDark ? 0.55 : 0.45)];
        _m3OutlineStrokeLayer.strokeColor = stroke.CGColor;
        _m3OutlineStrokeLayer.lineWidth = 1.0;
        [self updateCornerGeometry];
        return;
    }

    // 2. Optical Liquid Glass mode (LGSurfaceRoleLiquidChrome & LGSurfaceRoleHybridPill)
    _m3TonalSurfaceView.hidden = YES;
    _m3TonalSurfaceView.layer.mask = nil;
    _effectView.hidden = NO;
    _effectView.layer.mask = nil;

    if (_usingNativeiOS26Glass) {
        BOOL useClearStyle = cfg.clearCrystalLens || (cfg.visualMode == LGVisualModeLiquidGlassFocus);
        CGFloat density = fmin(fmax(cfg.glassBlurIntensity, 0.05), 0.90);
        UIColor *nativeTint = _customGlassTint;
        if (!nativeTint) {
            if (_role == LGSurfaceRoleLiquidChrome) {
                if (_customTonalFill) {
                    nativeTint = [_customTonalFill colorWithAlphaComponent:0.16 * density];
                } else if (cfg.visualMode == LGVisualModeAlternatingHybrid) {
                    nativeTint = [palette.primary colorWithAlphaComponent:0.08 * density];
                }
                // Pure LGVisualModeLiquidGlassFocus with no customGlassTint keeps nativeTint = nil for crystal water refraction!
            } else {
                UIColor *base = _customTonalFill ?: palette.primaryContainer;
                nativeTint = [base colorWithAlphaComponent:fmin(0.68, 0.25 + 0.35 * density)];
            }
        }

        if (_role == LGSurfaceRoleLiquidChrome) {
            _m3OutlineStrokeLayer.strokeColor = (_customOutlineColor ?: [UIColor colorWithWhite:1.0 alpha:(palette.isDark ? 0.24 : 0.48)]).CGColor;
            _m3OutlineStrokeLayer.lineWidth = 0.75;
        } else {
            _m3OutlineStrokeLayer.strokeColor = (_customOutlineColor ?: [UIColor colorWithWhite:1.0 alpha:(palette.isDark ? 0.30 : 0.55)]).CGColor;
            _m3OutlineStrokeLayer.lineWidth = 0.90;
        }

        BOOL interactive = _allowsInteractiveFlex && cfg.interactiveFlexGlass;
        UIVisualEffect *glassEffect = [LGLiquidGlassView makeNativeGlassEffectWithClearStyle:useClearStyle
                                                                                   tintColor:nativeTint
                                                                                 interactive:interactive];
        if (glassEffect) {
            _effectView.effect = glassEffect;
        }
    } else {
        _effectView.alpha = fmax(0.60, cfg.glassBlurIntensity);
        _legacyTonalOverlayView.backgroundColor = _customGlassTint ?: (_customTonalFill ?: palette.glassTintWash);
        _legacySheenLayer.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:(palette.isDark ? 0.24 : 0.46) * cfg.specularRimIntensity].CGColor,
            (id)[UIColor clearColor].CGColor
        ];
        _legacySheenLayer.locations = @[@0.0, @0.55];
        _m3OutlineStrokeLayer.strokeColor = (_customOutlineColor ?: [UIColor colorWithWhite:1.0 alpha:0.32]).CGColor;
    }

    [self updateCornerGeometry];
}

- (void)updateCornerGeometry {
    CGRect b = self.bounds;
    if (b.size.width <= 1.0 || b.size.height <= 1.0) return;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    CGFloat maxSideRadius = fmin(b.size.width, b.size.height) * 0.5;
    CGFloat tl = fmin(fmax(0.0, _radiusTL), maxSideRadius);
    CGFloat tr = fmin(fmax(0.0, _radiusTR), maxSideRadius);
    CGFloat br = fmin(fmax(0.0, _radiusBR), maxSideRadius);
    CGFloat bl = fmin(fmax(0.0, _radiusBL), maxSideRadius);
    CGFloat maxR = fmax(fmax(tl, tr), fmax(br, bl));

    if (_role == LGSurfaceRoleMaterialTonal) {
        // Opaque M3 tonal surface (_effectView is hidden): safe to mask _m3TonalSurfaceView ONLY
        if (_hasAsymmetricCorners) {
            _m3TonalSurfaceView.layer.cornerRadius = 0.0;
            UIBezierPath *maskPath = lg_variableRoundedRectPath(b, tl, tr, br, bl);
            _m3TonalMaskLayer.frame = b;
            _m3TonalMaskLayer.path = maskPath.CGPath;
            _m3TonalSurfaceView.layer.mask = _m3TonalMaskLayer;
        } else {
            _m3TonalSurfaceView.layer.mask = nil;
            _m3TonalSurfaceView.layer.cornerRadius = maxR;
        }
    } else {
        // Liquid Glass surface (_effectView is active): NEVER use layer.mask and NEVER pass nil to setCornerConfiguration:!
        _m3TonalSurfaceView.layer.mask = nil;
        _effectView.layer.mask = nil;
        self.layer.mask = nil;

        BOOL needsNativeUpdate = !_hasAppliedNativeCorners ||
                                 fabs(_appliedNativeTL - tl) > 0.05 ||
                                 fabs(_appliedNativeTR - tr) > 0.05 ||
                                 fabs(_appliedNativeBR - br) > 0.05 ||
                                 fabs(_appliedNativeBL - bl) > 0.05;
        BOOL usedNative = _hasAppliedNativeCorners;
        if (needsNativeUpdate) {
            usedNative = lg_applyNativeCornerConfiguration(_effectView, tl, tr, br, bl);
            if (usedNative) {
                _hasAppliedNativeCorners = YES;
                _appliedNativeTL = tl;
                _appliedNativeTR = tr;
                _appliedNativeBR = br;
                _appliedNativeBL = bl;
            }
        }

        if (!usedNative) {
            // Fallback on pre-iOS 26 without breaking CABackdropLayer
            if (_hasAsymmetricCorners) {
                CACornerMask cm = 0;
                CGFloat threshold = maxR * 0.55;
                if (tl >= threshold) cm |= kCALayerMinXMinYCorner;
                if (tr >= threshold) cm |= kCALayerMaxXMinYCorner;
                if (br >= threshold) cm |= kCALayerMaxXMaxYCorner;
                if (bl >= threshold) cm |= kCALayerMinXMaxYCorner;
                _effectView.layer.cornerRadius = maxR;
                _effectView.layer.maskedCorners = cm;
            } else {
                _effectView.layer.maskedCorners = (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner |
                                                   kCALayerMaxXMaxYCorner | kCALayerMinXMaxYCorner);
                _effectView.layer.cornerRadius = maxR;
            }
        }
    }

    // Update rim / outline stroke path matching exact per-corner geometry
    if (_hasAsymmetricCorners) {
        UIBezierPath *strokePath = lg_variableRoundedRectPath(
            CGRectInset(b, 0.5, 0.5),
            fmax(0.0, tl - 0.5),
            fmax(0.0, tr - 0.5),
            fmax(0.0, br - 0.5),
            fmax(0.0, bl - 0.5)
        );
        _m3OutlineStrokeLayer.frame = b;
        _m3OutlineStrokeLayer.path = strokePath.CGPath;
    } else {
        UIBezierPath *strokePath = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(b, 0.5, 0.5)
                                                              cornerRadius:fmax(0.0, maxR - 0.5)];
        _m3OutlineStrokeLayer.frame = b;
        _m3OutlineStrokeLayer.path = strokePath.CGPath;
    }

    [CATransaction commit];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    _m3TonalSurfaceView.frame = b;
    _effectView.frame = b;
    if (!_usingNativeiOS26Glass) {
        _legacyTonalOverlayView.frame = b;
        _legacySheenLayer.frame = b;
    }
    [self updateCornerGeometry];
}

@end
