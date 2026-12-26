#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LGSurfaceRole) {
    LGSurfaceRoleLiquidChrome  = 0, // Crystal-clear iOS 26/27 UIGlassEffect(.clear) optical refraction lens
    LGSurfaceRoleMaterialTonal = 1, // Genuine Material 3 Expressive opaque tonal container (primaryContainer / surfaceContainerHigh)
    LGSurfaceRoleHybridPill    = 2  // Expressive tinted glass pill / chip / floating control
};

@interface LGLiquidGlassView : UIView

@property (nonatomic, assign) LGSurfaceRole role;
@property (nonatomic, assign) CGFloat cornerRadius;
@property (nonatomic, assign) BOOL allowsInteractiveFlex;
@property (nonatomic, strong, nullable) UIColor *customTonalFill;
@property (nonatomic, strong, nullable) UIColor *customGlassTint;
@property (nonatomic, strong, nullable) UIColor *customOutlineColor;
@property (nonatomic, strong, readonly) UIView *contentView;

- (instancetype)initWithRole:(LGSurfaceRole)role cornerRadius:(CGFloat)cornerRadius;
- (instancetype)initWithRole:(LGSurfaceRole)role cornerRadius:(CGFloat)cornerRadius interactive:(BOOL)interactive;

/**
 * Applies Google Messages Material 3 Expressive per-corner radii (e.g. 24pt outer / 6pt grouped inner & directional tail).
 * Uses native iOS 26/27 UICornerConfiguration on UIVisualEffectView (ZERO layer.mask!) so UIGlassEffect CABackdropLayer
 * refraction remains 100% live on every asymmetric and symmetric bubble!
 */
- (void)setCornerRadiiTopLeft:(CGFloat)tl topRight:(CGFloat)tr bottomRight:(CGFloat)br bottomLeft:(CGFloat)bl;
- (void)refreshAppearance;

+ (nullable UIVisualEffect *)makeNativeGlassEffectWithClearStyle:(BOOL)useClear
                                                       tintColor:(nullable UIColor *)tintColor
                                                     interactive:(BOOL)interactive;
+ (BOOL)applyCornerConfigurationToView:(UIView *)targetView
                               topLeft:(CGFloat)tl
                              topRight:(CGFloat)tr
                           bottomRight:(CGFloat)br
                            bottomLeft:(CGFloat)bl;
+ (UIView *)glassFluidContainerWithSpacing:(CGFloat)spacing;

@end

NS_ASSUME_NONNULL_END
