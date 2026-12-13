#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LGSurfaceRole) {
    LGSurfaceRoleLiquidChrome  = 0, // Crystal-clear iOS 26 UIGlassEffect(.clear) optical refraction lens
    LGSurfaceRoleMaterialTonal = 1, // Monet-infused iOS 26 UIGlassEffect combining Material You tint + curved lensing
    LGSurfaceRoleHybridPill    = 2  // Interactive _UIFlexInteraction UIGlassEffect capsule (Badges, Pills, Buttons)
};

@interface LGLiquidGlassView : UIView

@property (nonatomic, assign) LGSurfaceRole role;
@property (nonatomic, assign) CGFloat cornerRadius;
@property (nonatomic, assign) BOOL allowsInteractiveFlex; // Enables iOS 26 _UIFlexInteraction physical fluid press
@property (nonatomic, strong, nullable) UIColor *customTonalFill;
@property (nonatomic, strong, readonly) UIView *contentView;

- (instancetype)initWithRole:(LGSurfaceRole)role cornerRadius:(CGFloat)cornerRadius;
- (instancetype)initWithRole:(LGSurfaceRole)role cornerRadius:(CGFloat)cornerRadius interactive:(BOOL)interactive;
- (void)refreshAppearance;

/**
 * Wraps child LGLiquidGlassViews inside an iOS 26 UIGlassContainerEffect view
 * so neighboring glass elements merge fluidly via SDF metaball blending.
 */
+ (UIView *)glassFluidContainerWithSpacing:(CGFloat)spacing;

@end

NS_ASSUME_NONNULL_END
