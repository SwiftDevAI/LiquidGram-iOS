#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const LGConfigDidChangeNotification;
extern NSNotificationName const LGMessageVaultDidUpdateNotification;

typedef NS_ENUM(NSInteger, LGVisualMode) {
    LGVisualModeAlternatingHybrid = 0, // Alternating Liquid Glass (.clear) + Material You tinted UIGlassEffect
    LGVisualModeLiquidGlassFocus  = 1, // Pure crystal-clear iOS 26 UIGlassEffect optical lensing
    LGVisualModeMaterialYouFocus  = 2  // Rich Material You Monet-tinted UIGlassEffect (.regular)
};

@interface LGConfig : NSObject

+ (instancetype)shared;

// Core Privacy & Vault features
@property (nonatomic, assign) BOOL antiDeleteEnabled;
@property (nonatomic, assign) BOOL editHistoryEnabled;
@property (nonatomic, assign) BOOL markSelfDeletes;

// Native iOS 26 Liquid Glass x Material You Visual Engine
@property (nonatomic, assign) BOOL customUIEnabled;
@property (nonatomic, assign) LGVisualMode visualMode;
@property (nonatomic, assign) BOOL clearCrystalLens;           // YES = UIGlassEffectStyleClear (strong optical refraction), NO = Regular
@property (nonatomic, assign) BOOL interactiveFlexGlass;       // YES = UIGlassEffect.isInteractive (_UIFlexInteraction fluid touch)
@property (nonatomic, assign) CGFloat glassBlurIntensity;      // Tint / density control (0.15 .. 1.0)
@property (nonatomic, assign) CGFloat specularRimIntensity;    // Accent saturation / rim intensity (0.0 .. 1.0)
@property (nonatomic, assign) CGFloat materialChromaBoost;     // 0.5 .. 1.5
@property (nonatomic, assign) BOOL extractSeedFromWallpaper;   // Dynamic Monet extraction
@property (nonatomic, copy) NSString *seedColorHex;            // Fallback / manual seed e.g. "#8B5CF6"
@property (nonatomic, assign) CGFloat bubbleCornerRadius;      // 14 .. 26

+ (BOOL)supportsNativeiOS26LiquidGlass;
- (UIColor *)activeSeedColor;
- (void)updateDynamicWallpaperSeed:(UIColor *)color;
- (void)resetToDefaults;

@end

NS_ASSUME_NONNULL_END
