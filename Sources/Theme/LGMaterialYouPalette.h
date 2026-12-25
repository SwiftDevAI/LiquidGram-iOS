#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LGMaterialYouPalette : NSObject

@property (nonatomic, strong, readonly) UIColor *seedColor;
@property (nonatomic, assign, readonly) BOOL isDark;

// Complete Material 3 Expressive Tonal Tokens (mapped 1:1 to ExpressiveUI's ExpressiveColors)
@property (nonatomic, strong, readonly) UIColor *primary;
@property (nonatomic, strong, readonly) UIColor *onPrimary;
@property (nonatomic, strong, readonly) UIColor *primaryContainer;
@property (nonatomic, strong, readonly) UIColor *onPrimaryContainer;

@property (nonatomic, strong, readonly) UIColor *secondary;
@property (nonatomic, strong, readonly) UIColor *secondaryContainer;
@property (nonatomic, strong, readonly) UIColor *onSecondaryContainer;

@property (nonatomic, strong, readonly) UIColor *tertiary;
@property (nonatomic, strong, readonly) UIColor *tertiaryContainer;
@property (nonatomic, strong, readonly) UIColor *onTertiaryContainer;

@property (nonatomic, strong, readonly) UIColor *surface;
@property (nonatomic, strong, readonly) UIColor *onSurface;
@property (nonatomic, strong, readonly) UIColor *onSurfaceVariant;
@property (nonatomic, strong, readonly) UIColor *surfaceContainerLowest;
@property (nonatomic, strong, readonly) UIColor *surfaceContainerLow;
@property (nonatomic, strong, readonly) UIColor *surfaceContainer;
@property (nonatomic, strong, readonly) UIColor *surfaceContainerHigh;
@property (nonatomic, strong, readonly) UIColor *surfaceContainerHighest;

@property (nonatomic, strong, readonly) UIColor *outline;
@property (nonatomic, strong, readonly) UIColor *outlineVariant;

@property (nonatomic, strong, readonly) UIColor *inverseSurface;
@property (nonatomic, strong, readonly) UIColor *inverseOnSurface;
@property (nonatomic, strong, readonly) UIColor *inversePrimary;

@property (nonatomic, strong, readonly) UIColor *error;
@property (nonatomic, strong, readonly) UIColor *errorContainer;
@property (nonatomic, strong, readonly) UIColor *onErrorContainer;

// Chat & Vault Semantic Tokens
@property (nonatomic, strong, readonly) UIColor *outgoingBubbleFill;
@property (nonatomic, strong, readonly) UIColor *incomingBubbleFill;
@property (nonatomic, strong, readonly) UIColor *glassTintWash;
@property (nonatomic, strong, readonly) UIColor *deletedBadgeFill;
@property (nonatomic, strong, readonly) UIColor *deletedBadgeText;
@property (nonatomic, strong, readonly) UIColor *editedBadgeFill;
@property (nonatomic, strong, readonly) UIColor *editedBadgeText;

+ (instancetype)currentPaletteForTraitCollection:(nullable UITraitCollection *)traits NS_SWIFT_NAME(current(for:));
+ (instancetype)paletteWithSeed:(UIColor *)seed isDark:(BOOL)isDark chromaBoost:(CGFloat)chromaBoost NS_SWIFT_NAME(make(seed:isDark:chromaBoost:));
+ (nullable UIColor *)extractDominantSeedFromImage:(UIImage *)image;

@end

NS_ASSUME_NONNULL_END
