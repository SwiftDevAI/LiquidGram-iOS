#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LGMaterialYouPalette : NSObject

@property (nonatomic, strong, readonly) UIColor *seedColor;
@property (nonatomic, assign, readonly) BOOL isDark;

// Core Material 3 Expressive Tonal Tokens
@property (nonatomic, strong, readonly) UIColor *primary;
@property (nonatomic, strong, readonly) UIColor *onPrimary;
@property (nonatomic, strong, readonly) UIColor *primaryContainer;
@property (nonatomic, strong, readonly) UIColor *onPrimaryContainer;

@property (nonatomic, strong, readonly) UIColor *secondaryContainer;
@property (nonatomic, strong, readonly) UIColor *onSecondaryContainer;

@property (nonatomic, strong, readonly) UIColor *tertiaryContainer;
@property (nonatomic, strong, readonly) UIColor *onTertiaryContainer;

@property (nonatomic, strong, readonly) UIColor *surfaceContainerLowest;
@property (nonatomic, strong, readonly) UIColor *surfaceContainer;
@property (nonatomic, strong, readonly) UIColor *surfaceContainerHigh;
@property (nonatomic, strong, readonly) UIColor *outlineVariant;

// Chat & Vault Semantic Tokens
@property (nonatomic, strong, readonly) UIColor *outgoingBubbleFill;
@property (nonatomic, strong, readonly) UIColor *incomingBubbleFill;
@property (nonatomic, strong, readonly) UIColor *glassTintWash;
@property (nonatomic, strong, readonly) UIColor *deletedBadgeFill;
@property (nonatomic, strong, readonly) UIColor *deletedBadgeText;
@property (nonatomic, strong, readonly) UIColor *editedBadgeFill;
@property (nonatomic, strong, readonly) UIColor *editedBadgeText;

+ (instancetype)currentPaletteForTraitCollection:(nullable UITraitCollection *)traits;
+ (instancetype)paletteWithSeed:(UIColor *)seed isDark:(BOOL)isDark chromaBoost:(CGFloat)chromaBoost;

/**
 * Extracts a vibrant Material You Monet seed color from a chat wallpaper UIImage.
 */
+ (nullable UIColor *)extractDominantSeedFromImage:(UIImage *)image;

@end

NS_ASSUME_NONNULL_END
