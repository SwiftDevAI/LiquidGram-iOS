#import "LGLiquidGlassView.h"
#import "LGMaterialYouPalette.h"
#import "../Core/LGConfig.h"

@interface LGLiquidGlassView ()
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *tonalOverlayView;
@property (nonatomic, strong) CAGradientLayer *specularSheenLayer;
@property (nonatomic, strong) CAGradientLayer *rimGradientLayer;
@property (nonatomic, strong) CAShapeLayer *rimMaskLayer;
@property (nonatomic, strong, readwrite) UIView *contentView;
@end

@implementation LGLiquidGlassView

- (instancetype)initWithRole:(LGSurfaceRole)role cornerRadius:(CGFloat)cornerRadius {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _role = role;
        _cornerRadius = cornerRadius;
        [self setupHierarchy];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(refreshAppearance)
                                                     name:LGConfigDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _role = LGSurfaceRoleLiquidChrome;
        _cornerRadius = 22.0;
        [self setupHierarchy];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(refreshAppearance)
                                                     name:LGConfigDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setupHierarchy {
    self.clipsToBounds = YES;
    self.layer.cornerCurve = kCACornerCurveContinuous;

    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
    _blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
    _blurView.userInteractionEnabled = NO;
    [self addSubview:_blurView];

    _tonalOverlayView = [[UIView alloc] init];
    _tonalOverlayView.userInteractionEnabled = NO;
    [self addSubview:_tonalOverlayView];

    // Diagonal Liquid Glass caustic specular sheen
    _specularSheenLayer = [CAGradientLayer layer];
    _specularSheenLayer.startPoint = CGPointMake(0.0, 0.0);
    _specularSheenLayer.endPoint = CGPointMake(1.0, 1.0);
    [self.layer addSublayer:_specularSheenLayer];

    // Iridescent specular rim (bright top-left reflection -> soft Monet bottom-right glow)
    _rimGradientLayer = [CAGradientLayer layer];
    _rimGradientLayer.startPoint = CGPointMake(0.05, 0.0);
    _rimGradientLayer.endPoint = CGPointMake(0.95, 1.0);

    _rimMaskLayer = [CAShapeLayer layer];
    _rimMaskLayer.fillColor = [UIColor clearColor].CGColor;
    _rimMaskLayer.lineWidth = 1.15;
    _rimGradientLayer.mask = _rimMaskLayer;
    [self.layer addSublayer:_rimGradientLayer];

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
    self.layer.cornerRadius = cornerRadius;
    [self setNeedsLayout];
}

- (void)setRole:(LGSurfaceRole)role {
    _role = role;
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

    self.layer.cornerRadius = _cornerRadius;

    CGFloat blurAlpha = cfg.glassBlurIntensity;
    CGFloat rimStrength = cfg.specularRimIntensity;

    // Adjust blend based on global LGVisualMode
    if (cfg.visualMode == LGVisualModeLiquidGlassFocus) {
        blurAlpha = fmin(1.0, blurAlpha + 0.12);
        rimStrength = fmin(1.0, rimStrength + 0.18);
    } else if (cfg.visualMode == LGVisualModeMaterialYouFocus) {
        blurAlpha = fmax(0.25, blurAlpha - 0.25);
        rimStrength = fmax(0.20, rimStrength - 0.25);
    }

    if (_role == LGSurfaceRoleLiquidChrome) {
        _blurView.alpha = blurAlpha;
        _tonalOverlayView.backgroundColor = _customTonalFill ?: palette.glassTintWash;
        _specularSheenLayer.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:(palette.isDark ? 0.20 : 0.45) * rimStrength].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.02].CGColor,
            (id)[palette.primary colorWithAlphaComponent:0.10 * rimStrength].CGColor
        ];
        _specularSheenLayer.locations = @[@0.0, @0.48, @1.0];
    } else if (_role == LGSurfaceRoleMaterialTonal) {
        _blurView.alpha = blurAlpha * 0.55;
        _tonalOverlayView.backgroundColor = _customTonalFill ?: [palette.surfaceContainerHigh colorWithAlphaComponent:0.86];
        _specularSheenLayer.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:(palette.isDark ? 0.10 : 0.28) * rimStrength].CGColor,
            (id)[UIColor clearColor].CGColor
        ];
        _specularSheenLayer.locations = @[@0.0, @0.6];
    } else {
        // HybridPill
        _blurView.alpha = blurAlpha * 0.85;
        _tonalOverlayView.backgroundColor = _customTonalFill ?: [palette.primaryContainer colorWithAlphaComponent:0.74];
        _specularSheenLayer.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.28 * rimStrength].CGColor,
            (id)[UIColor clearColor].CGColor,
            (id)[palette.primary colorWithAlphaComponent:0.16 * rimStrength].CGColor
        ];
        _specularSheenLayer.locations = @[@0.0, @0.5, @1.0];
    }

    UIColor *topRim = [UIColor colorWithWhite:1.0 alpha:(palette.isDark ? 0.48 : 0.78) * rimStrength];
    UIColor *midRim = [palette.primary colorWithAlphaComponent:0.32 * rimStrength];
    UIColor *botRim = [UIColor colorWithWhite:(palette.isDark ? 1.0 : 0.2) alpha:0.10 * rimStrength];
    _rimGradientLayer.colors = @[(id)topRim.CGColor, (id)midRim.CGColor, (id)botRim.CGColor];
    _rimGradientLayer.locations = @[@0.0, @0.52, @1.0];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    _blurView.frame = b;
    _tonalOverlayView.frame = b;
    _contentView.frame = b;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _specularSheenLayer.frame = b;
    _rimGradientLayer.frame = b;
    UIBezierPath *insetPath = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(b, 0.6, 0.6)
                                                         cornerRadius:fmax(0.0, _cornerRadius - 0.6)];
    _rimMaskLayer.frame = b;
    _rimMaskLayer.path = insetPath.CGPath;
    [CATransaction commit];
}

@end
