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

@interface LGLiquidGlassView ()
@property (nonatomic, assign) BOOL usingNativeiOS26Glass;
@property (nonatomic, strong) UIVisualEffectView *effectView;
// Genuine Material 3 Expressive opaque tonal container surface & subtle keyline
@property (nonatomic, strong) UIView *m3TonalSurfaceView;
@property (nonatomic, strong) CAShapeLayer *m3OutlineStrokeLayer;
@property (nonatomic, strong) CAShapeLayer *asymmetricMaskLayer;
@property (nonatomic, assign) BOOL hasAsymmetricCorners;
@property (nonatomic, assign) CGFloat radiusTL;
@property (nonatomic, assign) CGFloat radiusTR;
@property (nonatomic, assign) CGFloat radiusBR;
@property (nonatomic, assign) CGFloat radiusBL;
// Legacy fallback layers (iOS 15-18 glass mode only)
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

    // 1. Dedicated opaque Material 3 Expressive Tonal Container surface (containment via perceptual tone, not blur!)
    _m3TonalSurfaceView = [[UIView alloc] init];
    _m3TonalSurfaceView.userInteractionEnabled = NO;
    _m3TonalSurfaceView.layer.cornerCurve = kCACornerCurveContinuous;
    _m3TonalSurfaceView.hidden = YES;
    [self addSubview:_m3TonalSurfaceView];

    // 2. Optical Liquid Glass backdrop (native iOS 26/27 UIGlassEffect or iOS 15-18 blur fallback)
    if (_usingNativeiOS26Glass) {
        UIVisualEffect *initialEffect = [LGLiquidGlassView makeNativeGlassEffectWithClearStyle:YES
                                                                                     tintColor:nil
                                                                                   interactive:NO];
        _effectView = [[UIVisualEffectView alloc] initWithEffect:initialEffect];
        _effectView.layer.cornerCurve = kCACornerCurveContinuous;
        _effectView.layer.cornerRadius = _cornerRadius;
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

    // 3. Subtle 1pt Material 3 outlineVariant / glass rim stroke layer
    _m3OutlineStrokeLayer = [CAShapeLayer layer];
    _m3OutlineStrokeLayer.fillColor = [UIColor clearColor].CGColor;
    _m3OutlineStrokeLayer.lineWidth = 1.0;
    [self.layer addSublayer:_m3OutlineStrokeLayer];

    _asymmetricMaskLayer = [CAShapeLayer layer];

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

    // Genuine Material 3 Expressive mode: opaque perceptual tonal surface, zero muddy glass blur!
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

    // Optical Liquid Glass mode (LGSurfaceRoleLiquidChrome & LGSurfaceRoleHybridPill)
    _m3TonalSurfaceView.hidden = YES;
    _effectView.hidden = NO;

    if (_usingNativeiOS26Glass) {
        BOOL useClearStyle = cfg.clearCrystalLens || (cfg.visualMode == LGVisualModeLiquidGlassFocus);
        CGFloat density = fmin(fmax(cfg.glassBlurIntensity, 0.05), 0.90);
        UIColor *nativeTint = nil;
        if (_role == LGSurfaceRoleLiquidChrome) {
            if (_customTonalFill) {
                nativeTint = [_customTonalFill colorWithAlphaComponent:0.12 * density];
            } else if (cfg.visualMode != LGVisualModeLiquidGlassFocus) {
                nativeTint = [palette.primary colorWithAlphaComponent:0.08 * density];
            }
            _m3OutlineStrokeLayer.strokeColor = (_customOutlineColor ?: [UIColor colorWithWhite:1.0 alpha:(palette.isDark ? 0.18 : 0.35)]).CGColor;
            _m3OutlineStrokeLayer.lineWidth = 0.75;
        } else {
            UIColor *base = _customTonalFill ?: palette.primaryContainer;
            nativeTint = [base colorWithAlphaComponent:fmin(0.75, 0.35 + 0.35 * density)];
            _m3OutlineStrokeLayer.strokeColor = (_customOutlineColor ?: [palette.outlineVariant colorWithAlphaComponent:0.5]).CGColor;
            _m3OutlineStrokeLayer.lineWidth = 1.0;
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
        _legacyTonalOverlayView.backgroundColor = _customTonalFill ?: palette.glassTintWash;
        _legacySheenLayer.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:(palette.isDark ? 0.20 : 0.42) * cfg.specularRimIntensity].CGColor,
            (id)[UIColor clearColor].CGColor
        ];
        _legacySheenLayer.locations = @[@0.0, @0.55];
        _m3OutlineStrokeLayer.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.28].CGColor;
    }

    [self updateCornerGeometry];
}

- (void)updateCornerGeometry {
    CGRect b = self.bounds;
    if (b.size.width <= 1.0 || b.size.height <= 1.0) return;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    if (_hasAsymmetricCorners) {
        _m3TonalSurfaceView.layer.cornerRadius = 0.0;
        _effectView.layer.cornerRadius = 0.0;
        UIBezierPath *maskPath = lg_variableRoundedRectPath(b, _radiusTL, _radiusTR, _radiusBR, _radiusBL);
        _asymmetricMaskLayer.frame = b;
        _asymmetricMaskLayer.path = maskPath.CGPath;
        self.layer.mask = _asymmetricMaskLayer;

        UIBezierPath *strokePath = lg_variableRoundedRectPath(
            CGRectInset(b, 0.5, 0.5),
            fmax(0.0, _radiusTL - 0.5),
            fmax(0.0, _radiusTR - 0.5),
            fmax(0.0, _radiusBR - 0.5),
            fmax(0.0, _radiusBL - 0.5)
        );
        _m3OutlineStrokeLayer.frame = b;
        _m3OutlineStrokeLayer.path = strokePath.CGPath;
    } else {
        self.layer.mask = nil;
        _m3TonalSurfaceView.layer.cornerRadius = _cornerRadius;
        _effectView.layer.cornerRadius = _cornerRadius;
        UIBezierPath *strokePath = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(b, 0.5, 0.5)
                                                              cornerRadius:fmax(0.0, _cornerRadius - 0.5)];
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
