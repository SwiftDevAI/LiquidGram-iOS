#import "LGMaterialYouPalette.h"
#import "../Core/LGConfig.h"
#include <math.h>
#include <stdbool.h>

#pragma mark - Perceptual OkLab / OkLCh Tonal Solver (Material 3 HCT-equivalent CIE L* Tones 0..100)

static inline double lg_srgb_to_linear(double c) {
    return (c <= 0.04045) ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4);
}

static inline double lg_linear_to_srgb(double c) {
    if (c <= 0.0) return 0.0;
    if (c >= 1.0) return 1.0;
    return (c <= 0.0031308) ? (12.92 * c) : (1.055 * pow(c, 1.0 / 2.4) - 0.055);
}

static void lg_rgb_to_oklch(double r, double g, double b, double *outL, double *outC, double *outH) {
    double lr = lg_srgb_to_linear(r);
    double lg = lg_srgb_to_linear(g);
    double lb = lg_srgb_to_linear(b);

    double l = 0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb;
    double m = 0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb;
    double s = 0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb;

    double l_ = cbrt(fmax(0.0, l));
    double m_ = cbrt(fmax(0.0, m));
    double s_ = cbrt(fmax(0.0, s));

    double L = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_;
    double okA = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_;
    double okB = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_;

    *outL = L;
    *outC = hypot(okA, okB);
    *outH = atan2(okB, okA);
}

static bool lg_oklch_to_linear_rgb(double L, double C, double H, double *outLR, double *outLG, double *outLB) {
    double a = C * cos(H);
    double b = C * sin(H);

    double l_ = L + 0.3963377774 * a + 0.2158037573 * b;
    double m_ = L - 0.1055613458 * a - 0.0638541728 * b;
    double s_ = L - 0.0894841775 * a - 1.2914855480 * b;

    double l = l_ * l_ * l_;
    double m = m_ * m_ * m_;
    double s = s_ * s_ * s_;

    double lr = +4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s;
    double lg = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s;
    double lb = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s;

    *outLR = lr;
    *outLG = lg;
    *outLB = lb;
    const double eps = 0.0005;
    return (lr >= -eps && lr <= 1.0 + eps &&
            lg >= -eps && lg <= 1.0 + eps &&
            lb >= -eps && lb <= 1.0 + eps);
}

/**
 * Solves for an sRGB UIColor at Material 3 perceptual Tone `tone` (0..100 CIE L*),
 * OkLCh chroma `targetChroma` (0..0.32), and hue angle `hueRad` (radians),
 * binary-searching gamut boundaries so perceptual lightness never shifts!
 */
static UIColor *lg_m3ToneColor(double hueRad, double targetChroma, double tone, double alpha) {
    if (tone <= 0.0) return [UIColor colorWithWhite:0.0 alpha:(CGFloat)alpha];
    if (tone >= 100.0) return [UIColor colorWithWhite:1.0 alpha:(CGFloat)alpha];

    // CIE L* [0..100] -> D65 relative luminance Y -> OkLab perceptual L
    double Y = (tone > 8.0) ? pow((tone + 16.0) / 116.0, 3.0) : (tone / 903.2962962);
    double L = cbrt(fmin(fmax(Y, 0.0), 1.0));

    double lr = 0, lg = 0, lb = 0;
    double c = fmax(0.0, targetChroma);
    if (!lg_oklch_to_linear_rgb(L, c, hueRad, &lr, &lg, &lb)) {
        double lo = 0.0, hi = c;
        for (int iter = 0; iter < 14; iter++) {
            double mid = 0.5 * (lo + hi);
            double tr, tg, tb;
            if (lg_oklch_to_linear_rgb(L, mid, hueRad, &tr, &tg, &tb)) {
                lo = mid;
            } else {
                hi = mid;
            }
        }
        lg_oklch_to_linear_rgb(L, lo, hueRad, &lr, &lg, &lb);
    }

    return [UIColor colorWithRed:(CGFloat)lg_linear_to_srgb(lr)
                           green:(CGFloat)lg_linear_to_srgb(lg)
                            blue:(CGFloat)lg_linear_to_srgb(lb)
                           alpha:(CGFloat)alpha];
}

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

+ (instancetype)paletteWithSeed:(UIColor *)seed isDark:(BOOL)isDark chromaBoost:(CGFloat)chromaBoost {
    LGMaterialYouPalette *p = [[LGMaterialYouPalette alloc] init];
    p->_seedColor = seed;
    p->_isDark = isDark;

    CGFloat sr = 0.404, sg = 0.314, sb = 0.643, sa = 1.0;
    if (![seed getRed:&sr green:&sg blue:&sb alpha:&sa]) {
        CGFloat w = 0.5;
        if ([seed getWhite:&w alpha:&sa]) {
            sr = sg = sb = w;
        }
    }

    double seedL = 0.5, seedC = 0.14, seedH = -1.7;
    lg_rgb_to_oklch((double)sr, (double)sg, (double)sb, &seedL, &seedC, &seedH);

    // Expressive M3 Tonal Palettes:
    // Primary: full boosted chroma (minimum 0.13 in OkLCh ~ HCT chroma 48+)
    double boost = fmin(fmax((double)chromaBoost, 0.55), 1.60);
    double cPrimary        = fmin(fmax(seedC, 0.125) * boost, 0.28);
    double cSecondary      = fmin(fmax(cPrimary * 0.34, 0.036), 0.09);
    double cTertiary       = fmin(fmax(cPrimary * 0.68, 0.085), 0.19);
    double cNeutral        = fmin(fmax(cPrimary * 0.085, 0.008), 0.022);
    double cNeutralVariant = fmin(fmax(cPrimary * 0.16, 0.018), 0.042);

    double hPrimary   = seedH;
    double hSecondary = seedH + 0.12;             // Subtle harmonic shift
    double hTertiary  = seedH + (M_PI / 3.0);     // Material 3 +60 deg complementary expressive accent
    double hError     = 0.48;                     // Material 3 warm coral-red error hue (~27.5 deg in OkLab)
    double cError     = 0.185;

    if (isDark) {
        // Official Material 3 Dark Scheme Tones
        p->_primary                 = lg_m3ToneColor(hPrimary, cPrimary, 80.0, 1.0);
        p->_onPrimary               = lg_m3ToneColor(hPrimary, cPrimary, 20.0, 1.0);
        p->_primaryContainer        = lg_m3ToneColor(hPrimary, cPrimary, 30.0, 1.0);
        p->_onPrimaryContainer      = lg_m3ToneColor(hPrimary, cPrimary, 90.0, 1.0);

        p->_secondary               = lg_m3ToneColor(hSecondary, cSecondary, 80.0, 1.0);
        p->_secondaryContainer      = lg_m3ToneColor(hSecondary, cSecondary, 30.0, 1.0);
        p->_onSecondaryContainer    = lg_m3ToneColor(hSecondary, cSecondary, 90.0, 1.0);

        p->_tertiary                = lg_m3ToneColor(hTertiary, cTertiary, 80.0, 1.0);
        p->_tertiaryContainer       = lg_m3ToneColor(hTertiary, cTertiary, 30.0, 1.0);
        p->_onTertiaryContainer     = lg_m3ToneColor(hTertiary, cTertiary, 90.0, 1.0);

        // M3 Expressive Dark Surface Container Ladder (Tone 4 -> 6 -> 10 -> 12 -> 17 -> 22)
        p->_surfaceContainerLowest  = lg_m3ToneColor(hPrimary, cNeutral, 4.0,  1.0);
        p->_surface                 = lg_m3ToneColor(hPrimary, cNeutral, 6.0,  1.0);
        p->_surfaceContainerLow     = lg_m3ToneColor(hPrimary, cNeutral, 10.0, 1.0);
        p->_surfaceContainer        = lg_m3ToneColor(hPrimary, cNeutral, 12.0, 1.0);
        p->_surfaceContainerHigh    = lg_m3ToneColor(hPrimary, cNeutral, 17.0, 1.0);
        p->_surfaceContainerHighest = lg_m3ToneColor(hPrimary, cNeutral, 22.0, 1.0);

        p->_onSurface               = lg_m3ToneColor(hPrimary, cNeutral, 90.0, 1.0);
        p->_onSurfaceVariant        = lg_m3ToneColor(hPrimary, cNeutralVariant, 80.0, 1.0);
        p->_outline                 = lg_m3ToneColor(hPrimary, cNeutralVariant, 60.0, 1.0);
        p->_outlineVariant          = lg_m3ToneColor(hPrimary, cNeutralVariant, 30.0, 1.0);

        p->_inverseSurface          = lg_m3ToneColor(hPrimary, cNeutral, 90.0, 1.0);
        p->_inverseOnSurface        = lg_m3ToneColor(hPrimary, cNeutral, 20.0, 1.0);
        p->_inversePrimary          = lg_m3ToneColor(hPrimary, cPrimary, 40.0, 1.0);

        p->_error                   = lg_m3ToneColor(hError, cError, 80.0, 1.0);
        p->_errorContainer          = lg_m3ToneColor(hError, cError, 30.0, 1.0);
        p->_onErrorContainer        = lg_m3ToneColor(hError, cError, 90.0, 1.0);

        // Google Messages M3 Expressive Dark Chat Bubble Tokens (opaque perceptual tonal surfaces!)
        p->_outgoingBubbleFill      = lg_m3ToneColor(hPrimary, cPrimary, 30.0, 1.0);
        p->_incomingBubbleFill      = lg_m3ToneColor(hPrimary, cNeutralVariant, 17.0, 1.0);
        p->_glassTintWash           = lg_m3ToneColor(hPrimary, cPrimary, 35.0, 0.24);
    } else {
        // Official Material 3 Light Scheme Tones
        p->_primary                 = lg_m3ToneColor(hPrimary, cPrimary, 40.0, 1.0);
        p->_onPrimary               = lg_m3ToneColor(hPrimary, cPrimary, 100.0, 1.0);
        p->_primaryContainer        = lg_m3ToneColor(hPrimary, cPrimary, 90.0, 1.0);
        p->_onPrimaryContainer      = lg_m3ToneColor(hPrimary, cPrimary, 10.0, 1.0);

        p->_secondary               = lg_m3ToneColor(hSecondary, cSecondary, 40.0, 1.0);
        p->_secondaryContainer      = lg_m3ToneColor(hSecondary, cSecondary, 90.0, 1.0);
        p->_onSecondaryContainer    = lg_m3ToneColor(hSecondary, cSecondary, 10.0, 1.0);

        p->_tertiary                = lg_m3ToneColor(hTertiary, cTertiary, 40.0, 1.0);
        p->_tertiaryContainer       = lg_m3ToneColor(hTertiary, cTertiary, 90.0, 1.0);
        p->_onTertiaryContainer     = lg_m3ToneColor(hTertiary, cTertiary, 10.0, 1.0);

        // M3 Expressive Light Surface Container Ladder (Tone 100 -> 98 -> 96 -> 94 -> 92 -> 90)
        p->_surfaceContainerLowest  = lg_m3ToneColor(hPrimary, cNeutral, 100.0, 1.0);
        p->_surface                 = lg_m3ToneColor(hPrimary, cNeutral, 98.0,  1.0);
        p->_surfaceContainerLow     = lg_m3ToneColor(hPrimary, cNeutral, 96.0,  1.0);
        p->_surfaceContainer        = lg_m3ToneColor(hPrimary, cNeutral, 94.0,  1.0);
        p->_surfaceContainerHigh    = lg_m3ToneColor(hPrimary, cNeutral, 92.0,  1.0);
        p->_surfaceContainerHighest = lg_m3ToneColor(hPrimary, cNeutral, 90.0,  1.0);

        p->_onSurface               = lg_m3ToneColor(hPrimary, cNeutral, 10.0, 1.0);
        p->_onSurfaceVariant        = lg_m3ToneColor(hPrimary, cNeutralVariant, 30.0, 1.0);
        p->_outline                 = lg_m3ToneColor(hPrimary, cNeutralVariant, 50.0, 1.0);
        p->_outlineVariant          = lg_m3ToneColor(hPrimary, cNeutralVariant, 80.0, 1.0);

        p->_inverseSurface          = lg_m3ToneColor(hPrimary, cNeutral, 20.0, 1.0);
        p->_inverseOnSurface        = lg_m3ToneColor(hPrimary, cNeutral, 95.0, 1.0);
        p->_inversePrimary          = lg_m3ToneColor(hPrimary, cPrimary, 80.0, 1.0);

        p->_error                   = lg_m3ToneColor(hError, cError, 40.0, 1.0);
        p->_errorContainer          = lg_m3ToneColor(hError, cError, 90.0, 1.0);
        p->_onErrorContainer        = lg_m3ToneColor(hError, cError, 10.0, 1.0);

        // Google Messages M3 Expressive Light Chat Bubble Tokens
        p->_outgoingBubbleFill      = lg_m3ToneColor(hPrimary, cPrimary, 90.0, 1.0);
        p->_incomingBubbleFill      = lg_m3ToneColor(hPrimary, cNeutral, 94.0, 1.0);
        p->_glassTintWash           = lg_m3ToneColor(hPrimary, cPrimary, 88.0, 0.24);
    }

    p->_deletedBadgeFill = p->_errorContainer;
    p->_deletedBadgeText = p->_onErrorContainer;
    p->_editedBadgeFill  = p->_tertiaryContainer;
    p->_editedBadgeText  = p->_onTertiaryContainer;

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
        double L = 0, C = 0, H = 0;
        lg_rgb_to_oklch(r, g, b, &L, &C, &H);
        // Monet chroma scoring: favor vibrant mid-lightness wallpaper hues, ignore near-black/near-white
        if (L < 0.12 || L > 0.94) continue;
        double weight = 0.05 + C * 6.0;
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
