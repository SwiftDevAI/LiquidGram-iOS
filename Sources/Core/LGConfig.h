#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const LGConfigDidChangeNotification;
extern NSNotificationName const LGMessageVaultDidUpdateNotification;

typedef NS_ENUM(NSInteger, LGVisualMode) {
    LGVisualModeAlternatingHybrid = 0, // Alternating Liquid Glass chrome + Material You tonal surfaces
    LGVisualModeLiquidGlassFocus  = 1, // Heavy specular refraction with subtle Monet tint
    LGVisualModeMaterialYouFocus  = 2  // Expressive Material 3 tonal containers with glass rims
};

@interface LGConfig : NSObject

+ (instancetype)shared;

// Core Privacy & Vault features
@property (nonatomic, assign) BOOL antiDeleteEnabled;
@property (nonatomic, assign) BOOL editHistoryEnabled;
@property (nonatomic, assign) BOOL markSelfDeletes;

// Visual Engine (Liquid Glass x Material You)
@property (nonatomic, assign) BOOL customUIEnabled;
@property (nonatomic, assign) LGVisualMode visualMode;
@property (nonatomic, assign) CGFloat glassBlurIntensity;      // 0.2 .. 1.0
@property (nonatomic, assign) CGFloat specularRimIntensity;    // 0.0 .. 1.0
@property (nonatomic, assign) CGFloat materialChromaBoost;     // 0.5 .. 1.5
@property (nonatomic, assign) BOOL extractSeedFromWallpaper;   // Dynamic Monet extraction
@property (nonatomic, copy) NSString *seedColorHex;            // Fallback / manual seed e.g. "#6750A4"
@property (nonatomic, assign) CGFloat bubbleCornerRadius;      // 14 .. 26

- (UIColor *)activeSeedColor;
- (void)updateDynamicWallpaperSeed:(UIColor *)color;
- (void)resetToDefaults;

@end

NS_ASSUME_NONNULL_END
