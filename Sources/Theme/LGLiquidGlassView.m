#import "LGLiquidGlassView.h"
#import "LGMaterialYouPalette.h"
#import "../Core/LGConfig.h"
#import <objc/message.h>

@interface LGLiquidGlassView ()
@property (nonatomic, assign) BOOL usingNativeiOS26Glass;
@property (nonatomic, strong) UIVisualEffectView *effectView;
// Legacy fallback layers (only created on iOS 15-18 when UIGlassEffect is absent)
@property (nonatomic, strong, nullable) UIView *legacyTonalOverlayView;
@property (nonatomic, strong, nullable) CAGradientLayer *legacySheenLayer;
@property (nonatomic, strong, nullable) CAGradientLayer *legacyRimGradientLayer;
@property (nonatomic, strong, nullable) CAShapeLayer *legacyRimMaskLayer;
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
    // UIGlassEffectStyle: 0 = .regular, 1 = .clear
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
        _allowsInteractiveFlex = interactive;
        [self setupHierarchy];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(refreshAppearance)
                                                     name:LGConfigDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (instancetype)initWithFrame:(CGRect)frame {
    return [self initWithRole:LGSurfaceRoleLiquidChrome cornerRadius:22.0 interactive:NO];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setupHierarchy {
    _usingNativeiOS26Glass = [LGConfig supportsNativeiOS26LiquidGlass];
    self.backgroundColor = [UIColor clearColor];
    self.layer.cornerCurve = kCACornerCurveContinuous;

    if (_usingNativeiOS26Glass) {
        // CRITICAL for real iOS 26 Liquid Glass: do NOT clip outer caustic shadow or _UIFlexInteraction expansion!
        self.clipsToBounds = NO;

        UIVisualEffect *initialEffect = [LGLiquidGlassView makeNativeGlassEffectWithClearStyle:YES
                                                                                     tintColor:nil
                                                                                   interactive:NO];
        _effectView = [[UIVisualEffectView alloc] initWithEffect:initialEffect];
        _effectView.layer.cornerCurve = kCACornerCurveContinuous;
        _effectView.layer.cornerRadius = _cornerRadius;
        _effectView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_effectView];

        _contentView = [[UIView alloc] init];
        _contentView.backgroundColor = [UIColor clearColor];
        _contentView.translatesAutoresizingMaskIntoConstraints = NO;
        [_effectView.contentView addSubview:_contentView];

        [NSLayoutConstraint activateConstraints:@[
            [_contentView.topAnchor constraintEqualToAnchor:_effectView.contentView.topAnchor],
            [_contentView.bottomAnchor constraintEqualToAnchor:_effectView.contentView.bottomAnchor],
            [_contentView.leadingAnchor constraintEqualToAnchor:_effectView.contentView.leadingAnchor],
            [_contentView.trailingAnchor constraintEqualToAnchor:_effectView.contentView.trailingAnchor]
        ]];
    } else {
        // Legacy iOS 15-18 optical glass fallback
        self.clipsToBounds = YES;

        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
        _effectView = [[UIVisualEffectView alloc] initWithEffect:blur];
        _effectView.userInteractionEnabled = NO;
        [self addSubview:_effectView];

        _legacyTonalOverlayView = [[UIView alloc] init];
        _legacyTonalOverlayView.userInteractionEnabled = NO;
        [self addSubview:_legacyTonalOverlayView];

        _legacySheenLayer = [CAGradientLayer layer];
        _legacySheenLayer.startPoint = CGPointMake(0.0, 0.0);
        _legacySheenLayer.endPoint = CGPointMake(1.0, 1.0);
        [self.layer addSublayer:_legacySheenLayer];

        _legacyRimGradientLayer = [CAGradientLayer layer];
        _legacyRimGradientLayer.startPoint = CGPointMake(0.05, 0.0);
        _legacyRimGradientLayer.endPoint = CGPointMake(0.95, 1.0);

        _legacyRimMaskLayer = [CAShapeLayer layer];
        _legacyRimMaskLayer.fillColor = [UIColor clearColor].CGColor;
        _legacyRimMaskLayer.lineWidth = 1.15;
        _legacyRimGradientLayer.mask = _legacyRimMaskLayer;
        [self.layer addSublayer:_legacyRimGradientLayer];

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
    }

    [self refreshAppearance];
}

- (void)setCornerRadius:(CGFloat)cornerRadius {
    _cornerRadius = cornerRadius;
    if (_usingNativeiOS26Glass) {
        _effectView.layer.cornerRadius = cornerRadius;
    } else {
        self.layer.cornerRadius = cornerRadius;
    }
    [self setNeedsLayout];
}

- (void)setRole:(LGSurfaceRole)role {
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

- (void)traitCollectionDidChange:(nullable UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    [self refreshAppearance];
}

- (void)refreshAppearance {
    LGConfig *cfg = [LGConfig shared];
    LGMaterialYouPalette *palette = [LGMaterialYouPalette currentPaletteForTraitCollection:self.traitCollection];

    if (_usingNativeiOS26Glass) {
        _effectView.layer.cornerRadius = _cornerRadius;

        BOOL useClearStyle = cfg.clearCrystalLens;
        if (cfg.visualMode == LGVisualModeLiquidGlassFocus) {
            useClearStyle = YES;
        } else if (cfg.visualMode == LGVisualModeMaterialYouFocus && _role == LGSurfaceRoleMaterialTonal) {
            useClearStyle = NO;
        }

        // Compute genuine iOS 26 UIGlassEffect tintColor blending Material You Monet harmony with crystal optical refraction
        UIColor *nativeTint = nil;
        CGFloat density = fmin(fmax(cfg.glassBlurIntensity, 0.05), 0.90);

        if (_role == LGSurfaceRoleLiquidChrome) {
            if (cfg.visualMode == LGVisualModeLiquidGlassFocus) {
                // Pure untinted crystal lens — maximum curved-edge refraction & chromatic dispersion!
                nativeTint = _customTonalFill ? [_customTonalFill colorWithAlphaComponent:0.10 * density] : nil;
            } else {
                UIColor *base = _customTonalFill ?: palette.primary;
                nativeTint = [base colorWithAlphaComponent:0.12 * density];
            }
        } else if (_role == LGSurfaceRoleMaterialTonal) {
            // Expressive Material You Monet color infused directly into Apple's GPU UIGlassEffect shader!
            UIColor *base = _customTonalFill ?: palette.primary;
            CGFloat alpha = (cfg.visualMode == LGVisualModeMaterialYouFocus)
                ? fmin(0.65, 0.30 + 0.38 * density)
                : fmin(0.48, 0.18 + 0.32 * density);
            nativeTint = [base colorWithAlphaComponent:alpha];
        } else {
            // HybridPill (Deleted/Edited badges, interactive controls, toast)
            UIColor *base = _customTonalFill ?: palette.primary;
            nativeTint = [base colorWithAlphaComponent:fmin(0.58, 0.28 + 0.30 * density)];
        }

        BOOL interactive = _allowsInteractiveFlex && cfg.interactiveFlexGlass;
        UIVisualEffect *glassEffect = [LGLiquidGlassView makeNativeGlassEffectWithClearStyle:useClearStyle
                                                                                   tintColor:nativeTint
                                                                                 interactive:interactive];
        if (glassEffect) {
            _effectView.effect = glassEffect;
        }
        return;
    }

    // Legacy iOS 15-18 fallback rendering
    self.layer.cornerRadius = _cornerRadius;
    CGFloat blurAlpha = cfg.glassBlurIntensity;
    CGFloat rimStrength = cfg.specularRimIntensity;

    _effectView.alpha = fmax(0.55, blurAlpha);
    if (_role == LGSurfaceRoleLiquidChrome) {
        _legacyTonalOverlayView.backgroundColor = _customTonalFill ?: palette.glassTintWash;
    } else if (_role == LGSurfaceRoleMaterialTonal) {
        _legacyTonalOverlayView.backgroundColor = _customTonalFill ?: [palette.surfaceContainerHigh colorWithAlphaComponent:0.84];
    } else {
        _legacyTonalOverlayView.backgroundColor = _customTonalFill ?: [palette.primaryContainer colorWithAlphaComponent:0.74];
    }

    _legacySheenLayer.colors = @[
        (id)[UIColor colorWithWhite:1.0 alpha:(palette.isDark ? 0.20 : 0.45) * rimStrength].CGColor,
        (id)[UIColor clearColor].CGColor
    ];
    _legacySheenLayer.locations = @[@0.0, @0.55];

    UIColor *topRim = [UIColor colorWithWhite:1.0 alpha:(palette.isDark ? 0.48 : 0.78) * rimStrength];
    UIColor *midRim = [palette.primary colorWithAlphaComponent:0.32 * rimStrength];
    UIColor *botRim = [UIColor colorWithWhite:1.0 alpha:0.08 * rimStrength];
    _legacyRimGradientLayer.colors = @[(id)topRim.CGColor, (id)midRim.CGColor, (id)botRim.CGColor];
    _legacyRimGradientLayer.locations = @[@0.0, @0.52, @1.0];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    _effectView.frame = b;

    if (!_usingNativeiOS26Glass) {
        _legacyTonalOverlayView.frame = b;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _legacySheenLayer.frame = b;
        _legacyRimGradientLayer.frame = b;
        UIBezierPath *insetPath = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(b, 0.6, 0.6)
                                                             cornerRadius:fmax(0.0, _cornerRadius - 0.6)];
        _legacyRimMaskLayer.frame = b;
        _legacyRimMaskLayer.path = insetPath.CGPath;
        [CATransaction commit];
    }
}

@end
