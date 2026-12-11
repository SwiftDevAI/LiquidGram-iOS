#import "LGMaterialYouPalette.h"
#import "../Core/LGConfig.h"

@implementation LGMaterialYouPalette

+ (instancetype)currentPaletteForTraitCollection:(nullable UITraitCollection *)traits {
    BOOL isDark = YES;
    if (traits) {
        isDark = (traits.userInterfaceStyle != UIUserInterfaceStyleLight);
    } else {
        isDark = ([UIScreen mainScreen].traitCollection.userInterfaceStyle != UIUserInterfaceStyleLight);
    }
    LGConfig *cfg = [LGConfig shared];
    return [self paletteWithSeed:[cfg activeSeedColor]
                          isDark:isDark
                     chromaBoost:cfg.materialChromaBoost];
}

+ (UIColor *)hsbTone:(CGFloat)hue sat:(CGFloat)sat bri:(CGFloat)bri alpha:(CGFloat)alpha {
    CGFloat clampedH = fmod(hue + 1.0, 1.0);
    CGFloat clampedS = fmin(fmax(sat, 0.0), 1.0);
    CGFloat clampedB = fmin(fmax(bri, 0.0), 1.0);
    return [UIColor colorWithHue:clampedH saturation:clampedS brightness:clampedB alpha:alpha];
}

+ (instancetype)paletteWithSeed:(UIColor *)seed isDark:(BOOL)isDark chromaBoost:(CGFloat)chromaBoost {
    LGMaterialYouPalette *p = [[LGMaterialYouPalette alloc] init];
    p->_seedColor = seed;
    p->_isDark = isDark;

    CGFloat h = 0.62, s = 0.65, b = 0.90, a = 1.0;
    if (![seed getHue:&h saturation:&s brightness:&b alpha:&a]) {
        CGFloat white = 0.5;
        [seed getWhite:&white alpha:&a];
        s = 0.15;
    }

    CGFloat sat = fmin(fmax(s * chromaBoost, 0.25), 0.95);
    CGFloat secHue = fmod(h + 0.045, 1.0);
    CGFloat terHue = fmod(h + 0.14, 1.0);

    if (isDark) {
        p->_primary              = [self hsbTone:h sat:sat * 0.58 bri:0.98 alpha:1.0];
        p->_onPrimary            = [self hsbTone:h sat:sat * 0.85 bri:0.24 alpha:1.0];
        p->_primaryContainer     = [self hsbTone:h sat:sat * 0.78 bri:0.42 alpha:1.0];
        p->_onPrimaryContainer   = [self hsbTone:h sat:sat * 0.30 bri:0.98 alpha:1.0];

        p->_secondaryContainer   = [self hsbTone:secHue sat:sat * 0.48 bri:0.34 alpha:1.0];
        p->_onSecondaryContainer = [self hsbTone:secHue sat:sat * 0.22 bri:0.96 alpha:1.0];

        p->_tertiaryContainer    = [self hsbTone:terHue sat:sat * 0.55 bri:0.38 alpha:1.0];
        p->_onTertiaryContainer  = [self hsbTone:terHue sat:sat * 0.24 bri:0.97 alpha:1.0];

        p->_surfaceContainerLowest = [self hsbTone:h sat:sat * 0.18 bri:0.09 alpha:1.0];
        p->_surfaceContainer       = [self hsbTone:h sat:sat * 0.22 bri:0.15 alpha:1.0];
        p->_surfaceContainerHigh   = [self hsbTone:h sat:sat * 0.25 bri:0.21 alpha:1.0];
        p->_outlineVariant         = [self hsbTone:h sat:sat * 0.28 bri:0.45 alpha:0.42];

        p->_outgoingBubbleFill   = [self hsbTone:h sat:sat * 0.72 bri:0.44 alpha:0.86];
        p->_incomingBubbleFill   = [self hsbTone:secHue sat:sat * 0.26 bri:0.20 alpha:0.78];
        p->_glassTintWash        = [self hsbTone:h sat:sat * 0.45 bri:0.32 alpha:0.22];

        p->_deletedBadgeFill     = [UIColor colorWithRed:0.58 green:0.14 blue:0.20 alpha:0.72];
        p->_deletedBadgeText     = [UIColor colorWithRed:1.00 green:0.85 blue:0.87 alpha:1.0];
        p->_editedBadgeFill      = [self hsbTone:terHue sat:sat * 0.55 bri:0.38 alpha:0.72];
        p->_editedBadgeText      = [self hsbTone:terHue sat:sat * 0.20 bri:0.98 alpha:1.0];
    } else {
        p->_primary              = [self hsbTone:h sat:sat * 0.82 bri:0.68 alpha:1.0];
        p->_onPrimary            = [UIColor whiteColor];
        p->_primaryContainer     = [self hsbTone:h sat:sat * 0.24 bri:0.97 alpha:1.0];
        p->_onPrimaryContainer   = [self hsbTone:h sat:sat * 0.88 bri:0.26 alpha:1.0];

        p->_secondaryContainer   = [self hsbTone:secHue sat:sat * 0.18 bri:0.94 alpha:1.0];
        p->_onSecondaryContainer = [self hsbTone:secHue sat:sat * 0.75 bri:0.28 alpha:1.0];

        p->_tertiaryContainer    = [self hsbTone:terHue sat:sat * 0.22 bri:0.95 alpha:1.0];
        p->_onTertiaryContainer  = [self hsbTone:terHue sat:sat * 0.80 bri:0.28 alpha:1.0];

        p->_surfaceContainerLowest = [self hsbTone:h sat:sat * 0.04 bri:0.99 alpha:1.0];
        p->_surfaceContainer       = [self hsbTone:h sat:sat * 0.08 bri:0.95 alpha:1.0];
        p->_surfaceContainerHigh   = [self hsbTone:h sat:sat * 0.12 bri:0.91 alpha:1.0];
        p->_outlineVariant         = [self hsbTone:h sat:sat * 0.22 bri:0.72 alpha:0.45];

        p->_outgoingBubbleFill   = [self hsbTone:h sat:sat * 0.26 bri:0.96 alpha:0.88];
        p->_incomingBubbleFill   = [UIColor colorWithWhite:1.0 alpha:0.82];
        p->_glassTintWash        = [self hsbTone:h sat:sat * 0.28 bri:0.95 alpha:0.24];

        p->_deletedBadgeFill     = [UIColor colorWithRed:0.99 green:0.86 blue:0.88 alpha:0.88];
        p->_deletedBadgeText     = [UIColor colorWithRed:0.56 green:0.08 blue:0.16 alpha:1.0];
        p->_editedBadgeFill      = [self hsbTone:terHue sat:sat * 0.22 bri:0.94 alpha:0.88];
        p->_editedBadgeText      = [self hsbTone:terHue sat:sat * 0.85 bri:0.30 alpha:1.0];
    }

    return p;
}

+ (nullable UIColor *)extractDominantSeedFromImage:(UIImage *)image {
    if (!image.CGImage) return nil;
    enum { kSampleSize = 16 };
    uint8_t raw[kSampleSize * kSampleSize * 4] = {0};
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(raw, kSampleSize, kSampleSize, 8, kSampleSize * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) return nil;

    CGContextDrawImage(ctx, CGRectMake(0, 0, kSampleSize, kSampleSize), image.CGImage);
    CGContextRelease(ctx);

    double weightedR = 0, weightedG = 0, weightedB = 0, totalWeight = 0;
    for (size_t i = 0; i < (size_t)(kSampleSize * kSampleSize); i++) {
        double r = raw[i * 4] / 255.0;
        double g = raw[i * 4 + 1] / 255.0;
        double b = raw[i * 4 + 2] / 255.0;
        double maxC = fmax(r, fmax(g, b));
        double minC = fmin(r, fmin(g, b));
        double chroma = maxC - minC;
        // Favor saturated mid-tone pixels (Monet chroma scoring)
        double weight = 0.15 + chroma * 2.5;
        weightedR += r * weight;
        weightedG += g * weight;
        weightedB += b * weight;
        totalWeight += weight;
    }

    if (totalWeight <= 0.001) return nil;
    return [UIColor colorWithRed:(CGFloat)(weightedR / totalWeight)
                           green:(CGFloat)(weightedG / totalWeight)
                            blue:(CGFloat)(weightedB / totalWeight)
                           alpha:1.0];
}

@end
