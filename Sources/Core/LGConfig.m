#import "LGConfig.h"

NSNotificationName const LGConfigDidChangeNotification = @"com.liquidgram.configDidChange";
NSNotificationName const LGMessageVaultDidUpdateNotification = @"com.liquidgram.vaultDidUpdate";

static NSString * const kKeyPrefix = @"LG_";

@interface LGConfig ()
@property (nonatomic, strong, nullable) UIColor *cachedWallpaperSeed;
@property (nonatomic, strong) NSUserDefaults *defaults;
@end

@implementation LGConfig

+ (instancetype)shared {
    static LGConfig *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[LGConfig alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _defaults = [NSUserDefaults standardUserDefaults];
        [_defaults registerDefaults:@{
            @"LG_antiDeleteEnabled": @YES,
            @"LG_editHistoryEnabled": @YES,
            @"LG_markSelfDeletes": @YES,
            @"LG_customUIEnabled": @YES,
            @"LG_visualMode": @(LGVisualModeAlternatingHybrid),
            @"LG_glassBlurIntensity": @(0.82),
            @"LG_specularRimIntensity": @(0.75),
            @"LG_materialChromaBoost": @(1.08),
            @"LG_extractSeedFromWallpaper": @YES,
            @"LG_seedColorHex": @"#5B7CFA",
            @"LG_bubbleCornerRadius": @(20.0)
        }];
    }
    return self;
}

- (void)notifyChange {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:LGConfigDidChangeNotification object:self];
    });
}

#define LG_BOOL_PROP(getter, setter, key) \
- (BOOL)getter { return [self.defaults boolForKey:key]; } \
- (void)setter:(BOOL)val { [self.defaults setBool:val forKey:key]; [self notifyChange]; }

#define LG_FLOAT_PROP(getter, setter, key) \
- (CGFloat)getter { return (CGFloat)[self.defaults doubleForKey:key]; } \
- (void)setter:(CGFloat)val { [self.defaults setDouble:val forKey:key]; [self notifyChange]; }

LG_BOOL_PROP(antiDeleteEnabled, setAntiDeleteEnabled, @"LG_antiDeleteEnabled")
LG_BOOL_PROP(editHistoryEnabled, setEditHistoryEnabled, @"LG_editHistoryEnabled")
LG_BOOL_PROP(markSelfDeletes, setMarkSelfDeletes, @"LG_markSelfDeletes")
LG_BOOL_PROP(customUIEnabled, setCustomUIEnabled, @"LG_customUIEnabled")
LG_BOOL_PROP(extractSeedFromWallpaper, setExtractSeedFromWallpaper, @"LG_extractSeedFromWallpaper")

LG_FLOAT_PROP(glassBlurIntensity, setGlassBlurIntensity, @"LG_glassBlurIntensity")
LG_FLOAT_PROP(specularRimIntensity, setSpecularRimIntensity, @"LG_specularRimIntensity")
LG_FLOAT_PROP(materialChromaBoost, setMaterialChromaBoost, @"LG_materialChromaBoost")
LG_FLOAT_PROP(bubbleCornerRadius, setBubbleCornerRadius, @"LG_bubbleCornerRadius")

- (LGVisualMode)visualMode {
    return (LGVisualMode)[self.defaults integerForKey:@"LG_visualMode"];
}

- (void)setVisualMode:(LGVisualMode)visualMode {
    [self.defaults setInteger:visualMode forKey:@"LG_visualMode"];
    [self notifyChange];
}

- (NSString *)seedColorHex {
    return [self.defaults stringForKey:@"LG_seedColorHex"] ?: @"#5B7CFA";
}

- (void)setSeedColorHex:(NSString *)seedColorHex {
    [self.defaults setObject:[seedColorHex copy] forKey:@"LG_seedColorHex"];
    [self notifyChange];
}

- (void)updateDynamicWallpaperSeed:(UIColor *)color {
    if (!color) return;
    self.cachedWallpaperSeed = color;
    if (self.extractSeedFromWallpaper) {
        [self notifyChange];
    }
}

- (UIColor *)activeSeedColor {
    if (self.extractSeedFromWallpaper && self.cachedWallpaperSeed) {
        return self.cachedWallpaperSeed;
    }
    return [LGConfig colorFromHex:self.seedColorHex];
}

+ (UIColor *)colorFromHex:(NSString *)hexString {
    NSString *clean = [[hexString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] uppercaseString];
    if ([clean hasPrefix:@"#"]) clean = [clean substringFromIndex:1];
    if (clean.length != 6) return [UIColor colorWithRed:0.36 green:0.49 blue:0.98 alpha:1.0];
    unsigned int rgb = 0;
    [[NSScanner scannerWithString:clean] scanHexInt:&rgb];
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:1.0];
}

- (void)resetToDefaults {
    NSArray<NSString *> *keys = @[
        @"LG_antiDeleteEnabled", @"LG_editHistoryEnabled", @"LG_markSelfDeletes",
        @"LG_customUIEnabled", @"LG_visualMode", @"LG_glassBlurIntensity",
        @"LG_specularRimIntensity", @"LG_materialChromaBoost",
        @"LG_extractSeedFromWallpaper", @"LG_seedColorHex", @"LG_bubbleCornerRadius"
    ];
    for (NSString *k in keys) {
        [self.defaults removeObjectForKey:k];
    }
    [self notifyChange];
}

@end
