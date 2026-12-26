#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const LGConfigDidChangeNotification;
extern NSNotificationName const LGMessageVaultDidUpdateNotification;

typedef NS_ENUM(NSInteger, LGVisualMode) {
    LGVisualModeAlternatingHybrid = 0, // Incoming = iOS 27 Liquid Glass (.clear), Outgoing = Material 3 Expressive Tonal Container
    LGVisualModeLiquidGlassFocus  = 1, // Pure crystal-clear iOS 27 UIGlassEffect optical lensing
    LGVisualModeMaterialYouFocus  = 2  // Genuine Google Material 3 Expressive (opaque tonal containers + asymmetric grouped corners)
};

@interface LGConfig : NSObject

+ (instancetype)shared NS_SWIFT_NAME(sharedInstance());

// Core Privacy & Vault features
@property (nonatomic, assign) BOOL antiDeleteEnabled;
@property (nonatomic, assign) BOOL editHistoryEnabled;
@property (nonatomic, assign) BOOL markSelfDeletes;

// Material 3 Expressive x iOS 27 Liquid Glass Visual Engine
@property (nonatomic, assign) BOOL customUIEnabled;
@property (nonatomic, assign) LGVisualMode visualMode;
@property (nonatomic, assign) BOOL expressiveAsymmetricCorners; // Google Messages M3E grouped & directional corners (24pt / 6pt)
@property (nonatomic, assign) BOOL clearCrystalLens;            // YES = UIGlassEffectStyleClear, NO = Regular
@property (nonatomic, assign) BOOL interactiveFlexGlass;        // YES = UIGlassEffect.isInteractive
@property (nonatomic, assign) CGFloat glassBlurIntensity;       // Tint / density control (0.15 .. 1.0)
@property (nonatomic, assign) CGFloat specularRimIntensity;     // Accent rim intensity (0.0 .. 1.0)
@property (nonatomic, assign) CGFloat materialChromaBoost;      // 0.6 .. 1.5
@property (nonatomic, assign) BOOL extractSeedFromWallpaper;    // Dynamic Monet extraction
@property (nonatomic, copy) NSString *seedColorHex;             // Default "#6750A4" (Material 3 baseline seed)
@property (nonatomic, assign) CGFloat bubbleCornerRadius;       // Default 24.0 (M3 shape-xl)
@property (nonatomic, assign) CGFloat interfaceRoundness;       // Global UI roundness: 0.0 (square) .. 1.0 (full circle/capsule), default 0.75

+ (BOOL)supportsNativeiOS26LiquidGlass NS_SWIFT_NAME(supportsNativeLiquidGlass());
- (UIColor *)activeSeedColor NS_SWIFT_NAME(activeSeedColor());
- (void)updateDynamicWallpaperSeed:(UIColor *)color;
- (void)resetToDefaults NS_SWIFT_NAME(resetToDefaults());

@end

NS_ASSUME_NONNULL_END
