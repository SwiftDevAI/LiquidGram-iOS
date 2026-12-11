#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LGSurfaceRole) {
    LGSurfaceRoleLiquidChrome  = 0, // Frosted optical refraction + specular rim (NavBar, TabBar, Sheets)
    LGSurfaceRoleMaterialTonal = 1, // Material You tonal container + subtle glass sheen (Cards, Outgoing/Incoming)
    LGSurfaceRoleHybridPill    = 2  // Fused Liquid Glass + Material You accent capsule (Badges, Floating pills)
};

@interface LGLiquidGlassView : UIView

@property (nonatomic, assign) LGSurfaceRole role;
@property (nonatomic, assign) CGFloat cornerRadius;
@property (nonatomic, strong, nullable) UIColor *customTonalFill;
@property (nonatomic, strong, readonly) UIView *contentView;

- (instancetype)initWithRole:(LGSurfaceRole)role cornerRadius:(CGFloat)cornerRadius;
- (void)refreshAppearance;

@end

NS_ASSUME_NONNULL_END
