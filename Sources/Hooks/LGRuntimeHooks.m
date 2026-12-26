#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <math.h>

#import "LGSwiftBridge.h"
#import "../Core/LGSideloadFix.h"
#import "../Core/LGConfig.h"
#import "../Core/LGMessageVault.h"
#import "../Core/LGMTProtoInterceptor.h"
#import "../Theme/LGMaterialYouPalette.h"
#import "../Theme/LGLiquidGlassView.h"
#import "../UI/LGBubbleStatusBadgeView.h"
#import "../UI/LGEditHistorySheet.h"
#import "../UI/LGSettingsViewController.h"

static const void *kLGGlassOverlayKey        = &kLGGlassOverlayKey;
static const void *kLGGlassStateStampKey     = &kLGGlassStateStampKey;
static const void *kLGBubbleBadgeKey         = &kLGBubbleBadgeKey;
static const void *kLGBubbleTextCacheKey     = &kLGBubbleTextCacheKey;
static const void *kLGChatListCardKey        = &kLGChatListCardKey;
static const void *kLGChatListStampKey       = &kLGChatListStampKey;
static const void *kLGChatListAmbientKey     = &kLGChatListAmbientKey;
static const void *kLGStyledRowMarkerKey     = &kLGStyledRowMarkerKey;
static const void *kLGSettingsEntryRowKey    = &kLGSettingsEntryRowKey;
static const void *kLGRawPositionYKey        = &kLGRawPositionYKey;
static const void *kLGRawFrameOriginYKey     = &kLGRawFrameOriginYKey;
static const void *kLGGlassBgNativeCacheKey  = &kLGGlassBgNativeCacheKey;
static const void *kLGGlassBgM3FillKey       = &kLGGlassBgM3FillKey;
static const void *kLGGlassBgStampKey        = &kLGGlassBgStampKey;
static const void *kLGLiquidLensPillKey      = &kLGLiquidLensPillKey;
static const void *kLGLiquidLensStampKey     = &kLGLiquidLensStampKey;

static NSHashTable *gMountedBubbleNodes      = nil;
static NSHashTable *gMountedBgNodes          = nil;
static NSHashTable *gMountedBackdropViews    = nil;
static NSHashTable *gMountedChatListNodes    = nil;
static NSHashTable *gMountedGenericRowNodes  = nil;
static NSHashTable *gMountedSectionCards     = nil;
static NSHashTable *gMountedAmbientHosts     = nil;
static NSHashTable *gMountedSettingsTargets  = nil;
static NSHashTable *gMountedGlassBgViews     = nil;
static NSHashTable *gMountedLiquidLensViews  = nil;

static uint64_t gConfigGeneration            = 1;
static __weak UIImage *gLastSampledWallpaperImage = nil;
static Class gGlassBgViewClass               = Nil;
static BOOL gIsMutatingGlassBgEffect         = NO;
static BOOL gInStyleGlassBg                  = NO;

/**
 * UIKit throws NSInternalInconsistencyException if addSubview:/insertSubview: is called directly
 * on a UIVisualEffectView instead of its contentView. Always route dynamic subview hosts through this helper!
 */
static inline UIView *lg_safeSubviewHost(UIView *view) {
    if (view && [view isKindOfClass:[UIVisualEffectView class]]) {
        return ((UIVisualEffectView *)view).contentView;
    }
    return view;
}

#pragma mark - Safe Swizzle Helpers (Zero CydiaSubstrate Dependency)

static IMP lg_swizzleInstanceMethod(Class cls, SEL sel, IMP newImp) {
    if (!cls || !sel || !newImp) return NULL;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return NULL;
    const char *types = method_getTypeEncoding(m);
    IMP orig = method_getImplementation(m);
    if (!class_addMethod(cls, sel, newImp, types)) {
        method_setImplementation(m, newImp);
    }
    return orig;
}

static IMP lg_swizzleClassMethod(Class cls, SEL sel, IMP newImp) {
    if (!cls) return NULL;
    return lg_swizzleInstanceMethod(object_getClass((id)cls), sel, newImp);
}

static UIView *lg_viewFromNode(id node) {
    if (!node || ![NSThread isMainThread]) return nil;
    static SEL isLayerBackedSel = NULL;
    static SEL isNodeLoadedSel = NULL;
    static SEL viewSel = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        isLayerBackedSel = NSSelectorFromString(@"isLayerBacked");
        isNodeLoadedSel = NSSelectorFromString(@"isNodeLoaded");
        viewSel = @selector(view);
    });
    if ([node respondsToSelector:isLayerBackedSel] &&
        ((BOOL (*)(id, SEL))objc_msgSend)(node, isLayerBackedSel)) {
        return nil;
    }
    if ([node respondsToSelector:isNodeLoadedSel] &&
        !((BOOL (*)(id, SEL))objc_msgSend)(node, isNodeLoadedSel)) {
        return nil;
    }
    if ([node respondsToSelector:viewSel]) {
        return ((UIView *(*)(id, SEL))objc_msgSend)(node, viewSel);
    }
    return nil;
}

static id lg_nodeFromDisplayView(UIView *displayView) {
    if (!displayView) return nil;
    static SEL asyncNodeSel = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        asyncNodeSel = NSSelectorFromString(@"asyncdisplaykit_node");
    });
    if ([displayView respondsToSelector:asyncNodeSel]) {
        return ((id (*)(id, SEL))objc_msgSend)(displayView, asyncNodeSel);
    }
    return nil;
}

#pragma mark - 1. MTProto Network & RPC Anti-Delete / Anti-Edit Hooks

static NSData *(*orig_MTUnwrapMessage)(id, SEL, NSData *) = NULL;

static NSData *hook_MTUnwrapMessage(id self, SEL _cmd, NSData *data) {
    NSData *unwrapped = orig_MTUnwrapMessage ? orig_MTUnwrapMessage(self, _cmd, data) : data;
    if (!unwrapped) return nil;
    return [LGMTProtoInterceptor interceptIncomingTLPayload:unwrapped];
}

static id (*orig_MTSerializationParse)(id, SEL, NSData *) = NULL;

static id hook_MTSerializationParse(id self, SEL _cmd, NSData *data) {
    NSData *cleanData = [LGMTProtoInterceptor interceptIncomingTLPayload:data];
    id boxed = orig_MTSerializationParse ? orig_MTSerializationParse(self, _cmd, cleanData) : nil;
    if (boxed && cleanData) {
        [LGMTProtoInterceptor inspectParsedBoxedMessageIfEdited:boxed rawData:cleanData];
    }
    return boxed;
}

static void lg_installMTProtoHooks(BOOL allowClassScan) {
    if (!orig_MTUnwrapMessage) {
        Class internalParser = objc_getClass("MTInternalMessageParser");
        if (internalParser) {
            orig_MTUnwrapMessage = (NSData *(*)(id, SEL, NSData *))lg_swizzleClassMethod(
                internalParser,
                NSSelectorFromString(@"unwrapMessage:"),
                (IMP)hook_MTUnwrapMessage
            );
        }
    }

    if (!orig_MTSerializationParse) {
        SEL parseSel = NSSelectorFromString(@"parseMessage:");
        SEL layerSel = NSSelectorFromString(@"currentLayer");
        const char *directCandidates[] = {
            "_TtC12TelegramCore13Serialization",
            "TelegramCore.Serialization",
            "MTSerialization",
            "Serialization"
        };
        for (size_t i = 0; i < sizeof(directCandidates) / sizeof(directCandidates[0]); i++) {
            Class c = objc_getClass(directCandidates[i]);
            if (c && class_getInstanceMethod(c, parseSel) != NULL && class_getInstanceMethod(c, layerSel) != NULL) {
                orig_MTSerializationParse = (id (*)(id, SEL, NSData *))lg_swizzleInstanceMethod(
                    c, parseSel, (IMP)hook_MTSerializationParse
                );
                break;
            }
        }

        if (!orig_MTSerializationParse && allowClassScan) {
            Class internalParser = objc_getClass("MTInternalMessageParser");
            unsigned int classCount = 0;
            Class *classes = objc_copyClassList(&classCount);
            if (classes) {
                for (unsigned int i = 0; i < classCount; i++) {
                    Class c = classes[i];
                    if (c == internalParser) continue;
                    const char *cname = class_getName(c);
                    if (!cname || strstr(cname, "Serialization") == NULL) {
                        continue;
                    }
                    if (class_getInstanceMethod(c, parseSel) != NULL &&
                        class_getInstanceMethod(c, layerSel) != NULL) {
                        orig_MTSerializationParse = (id (*)(id, SEL, NSData *))lg_swizzleInstanceMethod(
                            c, parseSel, (IMP)hook_MTSerializationParse
                        );
                        break;
                    }
                }
                free(classes);
            }
        }
    }
}

#pragma mark - 2. Message Status Badge Tap Router

@interface LGInteractionCoordinator : NSObject
+ (void)handleBadgeTap:(LGBubbleStatusBadgeView *)badge;
@end

@implementation LGInteractionCoordinator

+ (void)handleBadgeTap:(LGBubbleStatusBadgeView *)badge {
    NSString *cachedText = objc_getAssociatedObject(badge, kLGBubbleTextCacheKey);
    [LGEditHistorySheet presentForMessageId:badge.messageId
                                    peerKey:badge.peerKey
                                  channelId:badge.channelId
                                currentText:cachedText
                                     fromVC:nil];
}

@end

#pragma mark - 3. «Настройки LiquidGram» Strictly Between «Мой профиль» & «Деньги» (Layer-Position Synchronized)

@interface LGSettingsEntryRowView : UIControl
@property (nonatomic, strong) LGLiquidGlassView *surfaceView;
@property (nonatomic, strong) UIView *iconBadge;
@property (nonatomic, strong) UIImageView *iconGlyph;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIView *modePill;
@property (nonatomic, strong) UILabel *modeLabel;
@property (nonatomic, strong) UIImageView *chevronView;
- (void)refreshAppearanceWithBaseRadius:(CGFloat)baseRadius;
@end

@implementation LGSettingsEntryRowView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];

        _surfaceView = [[LGLiquidGlassView alloc] initWithRole:LGSurfaceRoleLiquidChrome cornerRadius:26.0 interactive:YES];
        _surfaceView.userInteractionEnabled = NO;
        [self addSubview:_surfaceView];

        _iconBadge = [[UIView alloc] init];
        _iconBadge.userInteractionEnabled = NO;
        _iconBadge.layer.cornerCurve = kCACornerCurveContinuous;
        _iconBadge.layer.cornerRadius = 9.0;
        [self addSubview:_iconBadge];

        UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:15.0 weight:UIImageSymbolWeightBold];
        _iconGlyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"sparkles" withConfiguration:symCfg]];
        _iconGlyph.contentMode = UIViewContentModeScaleAspectFit;
        _iconGlyph.userInteractionEnabled = NO;
        [_iconBadge addSubview:_iconGlyph];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.text = @"Настройки LiquidGram";
        _titleLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightRegular];
        _titleLabel.userInteractionEnabled = NO;
        [self addSubview:_titleLabel];

        _modePill = [[UIView alloc] init];
        _modePill.userInteractionEnabled = NO;
        _modePill.layer.cornerCurve = kCACornerCurveContinuous;
        [self addSubview:_modePill];

        _modeLabel = [[UILabel alloc] init];
        _modeLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightBold];
        _modeLabel.textAlignment = NSTextAlignmentCenter;
        [_modePill addSubview:_modeLabel];

        UIImageSymbolConfiguration *chevCfg = [UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightSemibold];
        _chevronView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:chevCfg]];
        _chevronView.contentMode = UIViewContentModeScaleAspectFit;
        _chevronView.userInteractionEnabled = NO;
        [self addSubview:_chevronView];

        [self addTarget:self action:@selector(handleTap) forControlEvents:UIControlEventTouchUpInside];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap)];
        [self addGestureRecognizer:tap];
        [self refreshAppearanceWithBaseRadius:26.0];
    }
    return self;
}

- (void)handleTap {
    [LGSettingsViewController presentFromTopMostController];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:0.20 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(0.98, 0.98) : CGAffineTransformIdentity;
        self.alpha = highlighted ? 0.82 : 1.0;
    } completion:nil];
}

- (void)refreshAppearanceWithBaseRadius:(CGFloat)baseRadius {
    LGConfig *cfg = [LGConfig shared];
    LGMaterialYouPalette *p = [LGMaterialYouPalette currentPaletteForTraitCollection:self.traitCollection];

    BOOL customUI = cfg.customUIEnabled;
    BOOL isM3 = customUI && (cfg.visualMode == LGVisualModeMaterialYouFocus);
    BOOL isGlass = !customUI || (cfg.visualMode == LGVisualModeLiquidGlassFocus);
    CGFloat roundT = fmin(fmax(cfg.interfaceRoundness, 0.0), 1.0);

    CGFloat maxR = fmin(26.0, fmax(baseRadius, 24.0));
    CGFloat effectiveRadius = !customUI ? baseRadius : (8.0 + (maxR - 8.0) * roundT);

    _surfaceView.role = isM3 ? LGSurfaceRoleMaterialTonal : LGSurfaceRoleLiquidChrome;
    _surfaceView.cornerRadius = effectiveRadius;
    if (isM3) {
        _surfaceView.customTonalFill = p.surfaceContainerLow;
        _surfaceView.customOutlineColor = [p.outlineVariant colorWithAlphaComponent:0.45];
    } else {
        _surfaceView.customTonalFill = nil;
        _surfaceView.customGlassTint = isGlass
            ? nil
            : [p.primary colorWithAlphaComponent:0.16 * cfg.glassBlurIntensity];
        _surfaceView.customOutlineColor = [UIColor colorWithWhite:1.0 alpha:(p.isDark ? 0.25 : 0.55)];
    }
    [_surfaceView refreshAppearance];

    _iconBadge.backgroundColor = p.primary;
    _iconBadge.layer.cornerRadius = !customUI ? 15.0 : (6.0 + 9.0 * roundT);
    _iconGlyph.tintColor = p.onPrimary;
    _titleLabel.textColor = p.onSurface;

    _modeLabel.text = (cfg.visualMode == LGVisualModeLiquidGlassFocus)
        ? @"Glass"
        : ((cfg.visualMode == LGVisualModeMaterialYouFocus) ? @"Material 3" : @"Гибрид");
    _modePill.backgroundColor = p.tertiaryContainer;
    _modeLabel.textColor = p.onTertiaryContainer;
    _chevronView.tintColor = [p.onSurfaceVariant colorWithAlphaComponent:0.65];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    _surfaceView.frame = b;

    CGFloat iconSize = 30.0;
    _iconBadge.frame = CGRectMake(16.0, floor((b.size.height - iconSize) * 0.5), iconSize, iconSize);
    _iconGlyph.frame = CGRectInset(_iconBadge.bounds, 6.0, 6.0);

    CGFloat chevW = 10.0, chevH = 14.0;
    CGFloat chevX = b.size.width - 16.0 - chevW;
    _chevronView.frame = CGRectMake(chevX, floor((b.size.height - chevH) * 0.5), chevW, chevH);

    CGSize pillTextSz = [_modeLabel sizeThatFits:CGSizeMake(100, 22)];
    CGFloat pillW = ceil(pillTextSz.width) + 16.0;
    CGFloat pillH = 22.0;
    CGFloat pillX = chevX - 8.0 - pillW;
    _modePill.frame = CGRectMake(pillX, floor((b.size.height - pillH) * 0.5), pillW, pillH);
    _modePill.layer.cornerRadius = pillH * 0.5;
    _modeLabel.frame = _modePill.bounds;

    CGFloat titleX = 60.0;
    CGFloat titleW = fmax(40.0, pillX - 8.0 - titleX);
    _titleLabel.frame = CGRectMake(titleX, 0.0, titleW, b.size.height);
}

@end

// Active Settings container tracking for synchronous layer-position shifting of «Деньги» and all sections below «Мой профиль»
static __weak UIView *gActiveSettingsContainer            = nil;
static __weak UIView *gActiveMyProfileView                = nil;
static __weak LGSettingsEntryRowView *gActiveEntryRow     = nil;
static CGFloat gActiveMyProfileRawCenterY                 = 0.0;
static CGFloat gActiveMyProfileRawMaxY                    = 0.0;
static CGFloat gActiveSettingsRowHeight                   = 52.0;
static CGFloat gActiveSettingsSectionGap                  = 16.0;
static CGFloat gActiveSettingsShiftDeltaY                 = 68.0;
static BOOL gInInternalSettingsPositionAdjust             = NO;

static void (*orig_ASDisplayLayerSetPosition)(CALayer *, SEL, CGPoint) = NULL;
static void (*orig_ProfileInfoCardSetFrame)(UIView *, SEL, CGRect) = NULL;
static void (*orig_ASScrollViewSetContentSize)(UIScrollView *, SEL, CGSize) = NULL;

static void hook_ASScrollViewSetContentSize(UIScrollView *self, SEL _cmd, CGSize size) {
    if (!gInInternalSettingsPositionAdjust &&
        (UIView *)self == gActiveSettingsContainer &&
        gActiveEntryRow != nil &&
        !gActiveEntryRow.isHidden &&
        size.height > 100.0) {
        size.height += gActiveSettingsShiftDeltaY;
    }
    if (orig_ASScrollViewSetContentSize) {
        orig_ASScrollViewSetContentSize(self, _cmd, size);
    }
}

static BOOL lg_isSettingsShiftableSibling(UIView *sub, UIView *myProfileView, UIView *entryRow) {
    if (!sub || sub == myProfileView || sub == entryRow) return NO;
    const char *cls = object_getClassName(sub);
    if (!cls) return NO;
    if (strstr(cls, "ScrollIndicator") != NULL || strstr(cls, "LGChatListAmbientView") != NULL) {
        return NO;
    }
    if (lg_nodeFromDisplayView(sub) != nil) return YES;
    if (strstr(cls, "ProfileInfoCardView") != NULL) return YES;
    return NO;
}

static void lg_reconcileSettingsContainerLayout(UIView *container, UIView *myProfileView, LGSettingsEntryRowView *entryRow) {
    if (!container || !myProfileView || !entryRow) return;

    BOOL isV2Stack = (strstr(object_getClassName(container), "ProfileSectionStackView") != NULL);
    CGRect mpBounds = myProfileView.bounds;
    if (mpBounds.size.width < 80.0 || mpBounds.size.height < 30.0) return;

    NSNumber *savedMpRawCenter = objc_getAssociatedObject(myProfileView, kLGRawPositionYKey);
    CGFloat mpCenterY = savedMpRawCenter ? savedMpRawCenter.doubleValue : myProfileView.layer.position.y;
    CGFloat mpHeight = fmin(fmax(mpBounds.size.height, 50.0), 56.0);
    CGFloat mpRawMaxY = mpCenterY + mpHeight * 0.5;
    CGFloat gap = isV2Stack ? 14.0 : 16.0;
    CGFloat rowH = mpHeight;
    CGFloat deltaY = rowH + gap;

    gActiveMyProfileRawCenterY = mpCenterY;
    gActiveMyProfileRawMaxY = mpRawMaxY;
    gActiveSettingsRowHeight = rowH;
    gActiveSettingsSectionGap = gap;
    gActiveSettingsShiftDeltaY = deltaY;

    CGFloat maxShiftedBottom = mpRawMaxY + deltaY;

    gInInternalSettingsPositionAdjust = YES;
    for (UIView *sub in container.subviews) {
        if (!lg_isSettingsShiftableSibling(sub, myProfileView, entryRow)) continue;

        if (isV2Stack && strstr(object_getClassName(sub), "ProfileInfoCardView") != NULL) {
            NSNumber *rawOriginObj = objc_getAssociatedObject(sub, kLGRawFrameOriginYKey);
            CGFloat rawOriginY = 0.0;
            if (rawOriginObj) {
                rawOriginY = rawOriginObj.doubleValue;
            } else {
                rawOriginY = sub.frame.origin.y;
                objc_setAssociatedObject(sub, kLGRawFrameOriginYKey, @(rawOriginY), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            CGFloat desiredOriginY = (rawOriginY >= mpRawMaxY - 4.0) ? (rawOriginY + deltaY) : rawOriginY;
            CGRect f = sub.frame;
            if (fabs(f.origin.y - desiredOriginY) > 0.25) {
                f.origin.y = desiredOriginY;
                if (orig_ProfileInfoCardSetFrame) {
                    orig_ProfileInfoCardSetFrame(sub, @selector(setFrame:), f);
                } else {
                    sub.frame = f;
                }
            }
            if (CGRectGetMaxY(f) > maxShiftedBottom) {
                maxShiftedBottom = CGRectGetMaxY(f);
            }
        } else {
            NSNumber *rawPosObj = objc_getAssociatedObject(sub, kLGRawPositionYKey);
            CGFloat rawCenterY = 0.0;
            if (rawPosObj) {
                rawCenterY = rawPosObj.doubleValue;
            } else {
                rawCenterY = sub.layer.position.y;
                objc_setAssociatedObject(sub, kLGRawPositionYKey, @(rawCenterY), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            CGFloat desiredCenterY = (rawCenterY > mpCenterY + 10.0) ? (rawCenterY + deltaY) : rawCenterY;
            CGPoint curPos = sub.layer.position;
            if (fabs(curPos.y - desiredCenterY) > 0.25) {
                CGPoint targetPos = CGPointMake(curPos.x, desiredCenterY);
                if (orig_ASDisplayLayerSetPosition && [sub.layer isKindOfClass:objc_getClass("_ASDisplayLayer")]) {
                    orig_ASDisplayLayerSetPosition(sub.layer, @selector(setPosition:), targetPos);
                } else {
                    sub.layer.position = targetPos;
                }
            }
            CGFloat subBottom = desiredCenterY + sub.bounds.size.height * 0.5;
            if (subBottom > maxShiftedBottom) {
                maxShiftedBottom = subBottom;
            }
        }
    }
    if ([container isKindOfClass:[UIScrollView class]]) {
        UIScrollView *sv = (UIScrollView *)container;
        if (sv.contentSize.height > 0.0 && sv.contentSize.height < maxShiftedBottom + 24.0) {
            sv.contentSize = CGSizeMake(sv.contentSize.width, maxShiftedBottom + 32.0);
        }
    } else if (isV2Stack) {
        CGRect sf = container.frame;
        if (sf.size.height < maxShiftedBottom) {
            sf.size.height = maxShiftedBottom;
            container.frame = sf;
        }
    }
    gInInternalSettingsPositionAdjust = NO;

    CGRect mpFrame = myProfileView.frame;
    CGFloat cardX = (mpFrame.origin.x >= 8.0) ? mpFrame.origin.x : (isV2Stack ? 0.0 : 16.0);
    CGFloat cardW = (mpFrame.origin.x >= 8.0 || isV2Stack)
        ? mpFrame.size.width
        : fmax(120.0, container.bounds.size.width - 32.0);
    CGFloat baseCornerR = fmin(26.0, rowH * 0.5);

    CGRect targetFrame = CGRectMake(cardX, mpRawMaxY + gap, cardW, rowH);
    entryRow.hidden = (myProfileView.isHidden || myProfileView.alpha < 0.05);
    entryRow.alpha = myProfileView.alpha;
    if (!CGRectEqualToRect(entryRow.frame, targetFrame)) {
        entryRow.frame = targetFrame;
    }
    [entryRow refreshAppearanceWithBaseRadius:baseCornerR];
    [container bringSubviewToFront:entryRow];
}

static void hook_ASDisplayLayerSetPosition(CALayer *self, SEL _cmd, CGPoint pos) {
    UIView *container = gActiveSettingsContainer;
    if (!gInInternalSettingsPositionAdjust && container != nil) {
        id delegate = self.delegate;
        if (delegate && [delegate isKindOfClass:[UIView class]]) {
            UIView *v = (UIView *)delegate;
            UIView *mpView = gActiveMyProfileView;
            LGSettingsEntryRowView *entryRow = gActiveEntryRow;
            if (v.superview == container && v != entryRow) {
                // Record Telegram's raw unshifted layer position
                objc_setAssociatedObject(v, kLGRawPositionYKey, @(pos.y), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (v == mpView) {
                    if (orig_ASDisplayLayerSetPosition) {
                        orig_ASDisplayLayerSetPosition(self, _cmd, pos);
                    }
                    if ([NSThread isMainThread] && entryRow) {
                        lg_reconcileSettingsContainerLayout(container, mpView, entryRow);
                    }
                    return;
                } else if (gActiveMyProfileRawCenterY > 0.0 && pos.y > gActiveMyProfileRawCenterY + 10.0) {
                    // «Деньги» (Money) and every section below «Мой профиль»: shift synchronously by +68pt!
                    pos.y += gActiveSettingsShiftDeltaY;
                }
            }
        }
    }
    if (orig_ASDisplayLayerSetPosition) {
        orig_ASDisplayLayerSetPosition(self, _cmd, pos);
    }
}

static void lg_styleSettingsSectionCardView(id cardNodeOrNull, UIView *cardView);

static void hook_ProfileInfoCardSetFrame(UIView *self, SEL _cmd, CGRect frame) {
    UIView *container = gActiveSettingsContainer;
    if (!gInInternalSettingsPositionAdjust && container != nil && self.superview == container) {
        UIView *mpView = gActiveMyProfileView;
        LGSettingsEntryRowView *entryRow = gActiveEntryRow;
        if ((UIView *)self != (UIView *)entryRow) {
            objc_setAssociatedObject(self, kLGRawFrameOriginYKey, @(frame.origin.y), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (self == mpView) {
                if (orig_ProfileInfoCardSetFrame) {
                    orig_ProfileInfoCardSetFrame(self, _cmd, frame);
                }
                if ([NSThread isMainThread] && entryRow) {
                    lg_reconcileSettingsContainerLayout(container, mpView, entryRow);
                }
                lg_styleSettingsSectionCardView(self, self);
                return;
            } else if (gActiveMyProfileRawMaxY > 0.0 && frame.origin.y >= gActiveMyProfileRawMaxY - 4.0) {
                frame.origin.y += gActiveSettingsShiftDeltaY;
            }
        }
    }
    if (orig_ProfileInfoCardSetFrame) {
        orig_ProfileInfoCardSetFrame(self, _cmd, frame);
    }
    if ([NSThread isMainThread]) {
        lg_styleSettingsSectionCardView(self, self);
    }
}

static void lg_syncSettingsEntryRowInTarget(id targetNodeOrView) {
    if (!targetNodeOrView) return;

    id anchor = [LGSwiftBridge findMyProfileAnchorInSettingsNodeOrView:targetNodeOrView];
    UIView *myProfileView = [anchor isKindOfClass:[UIView class]] ? (UIView *)anchor : lg_viewFromNode(anchor);
    if (!myProfileView || !myProfileView.superview) {
        return;
    }

    UIView *container = myProfileView.superview;
    if (myProfileView.bounds.size.width < 80.0 || myProfileView.bounds.size.height < 30.0) {
        return;
    }

    @synchronized (gMountedSettingsTargets) {
        [gMountedSettingsTargets addObject:targetNodeOrView];
    }

    LGSettingsEntryRowView *entryRow = objc_getAssociatedObject(container, kLGSettingsEntryRowKey);
    if (!entryRow) {
        entryRow = [[LGSettingsEntryRowView alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(container, kLGSettingsEntryRowKey, entryRow, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [container addSubview:entryRow];
    } else if (entryRow.superview != container) {
        [container addSubview:entryRow];
    }

    if (!objc_getAssociatedObject(myProfileView, kLGRawPositionYKey)) {
        objc_setAssociatedObject(myProfileView, kLGRawPositionYKey, @(myProfileView.layer.position.y), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!objc_getAssociatedObject(myProfileView, kLGRawFrameOriginYKey)) {
        objc_setAssociatedObject(myProfileView, kLGRawFrameOriginYKey, @(myProfileView.frame.origin.y), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    gActiveSettingsContainer = container;
    gActiveMyProfileView = myProfileView;
    gActiveEntryRow = entryRow;

    lg_reconcileSettingsContainerLayout(container, myProfileView, entryRow);
}

static BOOL gPendingSettingsSync = NO;
static __weak id gLastPeerInfoSettingsNode = nil;

static void lg_scheduleSettingsSyncForPeerInfoNode(id peerInfoNode) {
    if (peerInfoNode) {
        gLastPeerInfoSettingsNode = peerInfoNode;
    }
    if (gPendingSettingsSync) return;
    gPendingSettingsSync = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        gPendingSettingsSync = NO;
        id strongNode = gLastPeerInfoSettingsNode;
        if (strongNode) {
            lg_syncSettingsEntryRowInTarget(strongNode);
        }
    });
}

#pragma mark - 4. Full-App GlassBackgroundView & LiquidLensView Chrome Styling (Tab Bar, Nav Buttons, Search, Chat Input)

static void lg_styleGlassBackgroundView(UIView *glassBgView) {
    if (!glassBgView || gInStyleGlassBg || ![NSThread isMainThread]) return;

    @synchronized (gMountedGlassBgViews) {
        [gMountedGlassBgViews addObject:glassBgView];
    }

    UIVisualEffectView *nativeView = objc_getAssociatedObject(glassBgView, kLGGlassBgNativeCacheKey);
    if (!nativeView) {
        nativeView = [LGSwiftBridge extractNativeEffectViewFromGlassBackground:glassBgView];
        if (nativeView) {
            objc_setAssociatedObject(glassBgView, kLGGlassBgNativeCacheKey, nativeView, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    if (!nativeView) return;

    UIView *m3Fill = objc_getAssociatedObject(glassBgView, kLGGlassBgM3FillKey);
    LGConfig *cfg = [LGConfig shared];

    if (!cfg.customUIEnabled || ![LGSwiftBridge isGlassBackgroundVisible:glassBgView]) {
        m3Fill.hidden = YES;
        objc_setAssociatedObject(glassBgView, kLGGlassBgStampKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        return;
    }

    CGRect b = (nativeView.bounds.size.width > 1.0 && nativeView.bounds.size.height > 1.0)
        ? nativeView.bounds
        : glassBgView.bounds;
    if (b.size.width < 4.0 || b.size.height < 4.0) return;

    CGFloat minSide = fmin(b.size.width, b.size.height);
    BOOL isPureGlass = (cfg.visualMode == LGVisualModeLiquidGlassFocus);
    BOOL isPureM3    = (cfg.visualMode == LGVisualModeMaterialYouFocus);
    BOOL useClear    = isPureGlass || cfg.clearCrystalLens;
    CGFloat roundT   = fmin(fmax(cfg.interfaceRoundness, 0.0), 1.0);

    // Smoothly interpolate button/bar radius from crisp square (0%) to 100% round circle/capsule (100%)
    BOOL isCompactIconBtn = (fabs(b.size.width - b.size.height) <= 8.0 && minSide <= 58.0);
    CGFloat minR = isCompactIconBtn ? 8.0 : 10.0;
    CGFloat maxR = minSide * 0.5;
    CGFloat targetRadius = minR + (maxR - minR) * roundT;

    NSString *effectStamp = [NSString stringWithFormat:@"%llu_%ld_%d_%.1f_%.1f_%.2f_%ld",
                             (unsigned long long)gConfigGeneration,
                             (long)cfg.visualMode,
                             (int)useClear,
                             b.size.width,
                             b.size.height,
                             targetRadius,
                             (long)glassBgView.traitCollection.userInterfaceStyle];
    NSString *prevStamp = objc_getAssociatedObject(glassBgView, kLGGlassBgStampKey);
    if ([effectStamp isEqualToString:prevStamp] && (isPureM3 || nativeView.effect != nil)) {
        if (isPureM3 && m3Fill) {
            m3Fill.frame = nativeView.bounds;
        }
        return;
    }
    objc_setAssociatedObject(glassBgView, kLGGlassBgStampKey, effectStamp, OBJC_ASSOCIATION_COPY_NONATOMIC);

    gInStyleGlassBg = YES;
    LGMaterialYouPalette *palette = [LGMaterialYouPalette currentPaletteForTraitCollection:glassBgView.traitCollection];

    // IMPORTANT: Never set nativeView.hidden = YES (GlassBackgroundView.hitTest routes touches through nativeView!)
    nativeView.hidden = NO;
    nativeView.layer.mask = nil;
    nativeView.layer.cornerCurve = kCACornerCurveContinuous;
    nativeView.layer.cornerRadius = targetRadius;
    [LGLiquidGlassView applyCornerConfigurationToView:nativeView
                                              topLeft:targetRadius
                                             topRight:targetRadius
                                          bottomRight:targetRadius
                                           bottomLeft:targetRadius];

    UIView *safeContent = nativeView.contentView;
    if (isPureM3) {
        if (!m3Fill) {
            m3Fill = [[UIView alloc] initWithFrame:nativeView.bounds];
            m3Fill.userInteractionEnabled = NO;
            m3Fill.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            m3Fill.layer.cornerCurve = kCACornerCurveContinuous;
            objc_setAssociatedObject(glassBgView, kLGGlassBgM3FillKey, m3Fill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [safeContent insertSubview:m3Fill atIndex:0];
        } else if (m3Fill.superview != safeContent) {
            [safeContent insertSubview:m3Fill atIndex:0];
        } else {
            [safeContent sendSubviewToBack:m3Fill];
        }
        m3Fill.hidden = NO;
        m3Fill.frame = nativeView.bounds;
        m3Fill.backgroundColor = palette.surfaceContainerHigh;
        m3Fill.layer.cornerRadius = targetRadius;
        m3Fill.layer.borderWidth = 1.0;
        m3Fill.layer.borderColor = [palette.outlineVariant colorWithAlphaComponent:(palette.isDark ? 0.55 : 0.45)].CGColor;
    } else {
        m3Fill.hidden = YES;

        UIColor *glassTint = isPureGlass
            ? nil
            : [palette.primary colorWithAlphaComponent:0.14 * fmin(fmax(cfg.glassBlurIntensity, 0.15), 0.90)];
        UIVisualEffect *desiredEffect = [LGLiquidGlassView makeNativeGlassEffectWithClearStyle:useClear
                                                                                     tintColor:glassTint
                                                                                   interactive:cfg.interactiveFlexGlass];
        if (desiredEffect) {
            gIsMutatingGlassBgEffect = YES;
            nativeView.effect = desiredEffect;
            gIsMutatingGlassBgEffect = NO;
        }
    }
    gInStyleGlassBg = NO;
}

static void lg_styleLiquidLensTabBarView(UIView *lensView) {
    if (!lensView || ![NSThread isMainThread]) return;

    @synchronized (gMountedLiquidLensViews) {
        [gMountedLiquidLensViews addObject:lensView];
    }

    UIView *restingPill = [LGSwiftBridge extractRestingPillFromLiquidLensView:lensView];
    if (!restingPill) return;

    // CRITICAL FIX: restingBackgroundView inside LiquidLensView IS a UIVisualEffectView!
    // Subviews MUST be added to pillHost = lg_safeSubviewHost(restingPill) (its .contentView), NEVER to restingPill directly!
    UIView *pillHost = lg_safeSubviewHost(restingPill);
    if (!pillHost) return;

    UIView *m3ActivePill = objc_getAssociatedObject(restingPill, kLGLiquidLensPillKey);
    LGConfig *cfg = [LGConfig shared];

    CGRect pb = restingPill.bounds;
    if (pb.size.width < 4.0 || pb.size.height < 4.0) return;
    CGFloat minSide = fmin(pb.size.width, pb.size.height);

    if (!cfg.customUIEnabled) {
        m3ActivePill.hidden = YES;
        objc_setAssociatedObject(restingPill, kLGLiquidLensStampKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        return;
    }

    BOOL isPureGlass = (cfg.visualMode == LGVisualModeLiquidGlassFocus);
    BOOL isPureM3    = (cfg.visualMode == LGVisualModeMaterialYouFocus);
    CGFloat roundT   = fmin(fmax(cfg.interfaceRoundness, 0.0), 1.0);
    CGFloat minPillR = 8.0;
    CGFloat maxPillR = minSide * 0.5;
    CGFloat pillRadius = minPillR + (maxPillR - minPillR) * roundT;

    NSString *stamp = [NSString stringWithFormat:@"%llu_%ld_%.1f_%.1f_%.2f_%ld",
                       (unsigned long long)gConfigGeneration,
                       (long)cfg.visualMode,
                       pb.size.width,
                       pb.size.height,
                       pillRadius,
                       (long)lensView.traitCollection.userInterfaceStyle];
    NSString *prevStamp = objc_getAssociatedObject(restingPill, kLGLiquidLensStampKey);
    if ([stamp isEqualToString:prevStamp]) {
        if (m3ActivePill && !m3ActivePill.isHidden) {
            m3ActivePill.frame = pillHost.bounds;
        }
        return;
    }
    objc_setAssociatedObject(restingPill, kLGLiquidLensStampKey, stamp, OBJC_ASSOCIATION_COPY_NONATOMIC);

    restingPill.layer.mask = nil;
    restingPill.layer.cornerCurve = kCACornerCurveContinuous;
    restingPill.layer.cornerRadius = pillRadius;
    [LGLiquidGlassView applyCornerConfigurationToView:restingPill
                                              topLeft:pillRadius
                                             topRight:pillRadius
                                          bottomRight:pillRadius
                                           bottomLeft:pillRadius];

    if (isPureGlass) {
        // Pure Liquid Glass mode: keep Apple/Telegram's crystal resting lens untouched
        m3ActivePill.hidden = YES;
        return;
    }

    if (!m3ActivePill) {
        m3ActivePill = [[UIView alloc] initWithFrame:pillHost.bounds];
        m3ActivePill.userInteractionEnabled = NO;
        m3ActivePill.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        m3ActivePill.layer.cornerCurve = kCACornerCurveContinuous;
        objc_setAssociatedObject(restingPill, kLGLiquidLensPillKey, m3ActivePill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [pillHost insertSubview:m3ActivePill atIndex:0];
    } else if (m3ActivePill.superview != pillHost) {
        [pillHost insertSubview:m3ActivePill atIndex:0];
    }

    LGMaterialYouPalette *p = [LGMaterialYouPalette currentPaletteForTraitCollection:lensView.traitCollection];

    m3ActivePill.hidden = NO;
    m3ActivePill.frame = pillHost.bounds;
    m3ActivePill.layer.cornerRadius = pillRadius;
    if (isPureM3) {
        m3ActivePill.backgroundColor = p.secondaryContainer;
        m3ActivePill.layer.borderWidth = 0.0;
    } else {
        // Hybrid: M3 active indicator pill geometry tinted over Liquid Glass!
        m3ActivePill.backgroundColor = [p.primary colorWithAlphaComponent:(p.isDark ? 0.24 : 0.18)];
        m3ActivePill.layer.borderWidth = 0.8;
        m3ActivePill.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:(p.isDark ? 0.28 : 0.55)].CGColor;
    }
}

#pragma mark - 5. Ambient Monet Backdrop & Universal List / Settings Card Styling

@interface LGChatListAmbientView : UIView
@property (nonatomic, strong) CAGradientLayer *baseGradient;
@property (nonatomic, strong) CAGradientLayer *orbTopLeft;
@property (nonatomic, strong) CAGradientLayer *orbBottomRight;
- (void)refreshWithPalette:(LGMaterialYouPalette *)palette mode:(LGVisualMode)mode;
@end

@implementation LGChatListAmbientView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.clipsToBounds = YES;

        _baseGradient = [CAGradientLayer layer];
        _baseGradient.startPoint = CGPointMake(0.0, 0.0);
        _baseGradient.endPoint = CGPointMake(1.0, 1.0);
        [self.layer addSublayer:_baseGradient];

        _orbTopLeft = [CAGradientLayer layer];
        _orbTopLeft.type = kCAGradientLayerRadial;
        _orbTopLeft.startPoint = CGPointMake(0.5, 0.5);
        _orbTopLeft.endPoint = CGPointMake(1.0, 1.0);
        [self.layer addSublayer:_orbTopLeft];

        _orbBottomRight = [CAGradientLayer layer];
        _orbBottomRight.type = kCAGradientLayerRadial;
        _orbBottomRight.startPoint = CGPointMake(0.5, 0.5);
        _orbBottomRight.endPoint = CGPointMake(1.0, 1.0);
        [self.layer addSublayer:_orbBottomRight];
    }
    return self;
}

- (void)refreshWithPalette:(LGMaterialYouPalette *)p mode:(LGVisualMode)mode {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    self.backgroundColor = p.surface;
    if (mode == LGVisualModeMaterialYouFocus) {
        _baseGradient.hidden = YES;
        _orbTopLeft.hidden = YES;
        _orbBottomRight.hidden = YES;
    } else {
        _baseGradient.hidden = NO;
        _orbTopLeft.hidden = NO;
        _orbBottomRight.hidden = NO;

        _baseGradient.colors = @[
            (id)[p.primaryContainer colorWithAlphaComponent:(p.isDark ? 0.34 : 0.42)].CGColor,
            (id)p.surface.CGColor,
            (id)[p.tertiaryContainer colorWithAlphaComponent:(p.isDark ? 0.28 : 0.38)].CGColor
        ];
        _orbTopLeft.colors = @[
            (id)[p.primary colorWithAlphaComponent:(p.isDark ? 0.30 : 0.22)].CGColor,
            (id)[UIColor clearColor].CGColor
        ];
        _orbBottomRight.colors = @[
            (id)[p.tertiary colorWithAlphaComponent:(p.isDark ? 0.26 : 0.22)].CGColor,
            (id)[UIColor clearColor].CGColor
        ];
    }

    [CATransaction commit];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGRect b = self.bounds;
    _baseGradient.frame = b;
    CGFloat orbD = fmax(b.size.width, 320.0) * 0.95;
    _orbTopLeft.frame = CGRectMake(-orbD * 0.30, 30.0, orbD, orbD);
    _orbBottomRight.frame = CGRectMake(b.size.width - orbD * 0.65, b.size.height - orbD * 0.85, orbD, orbD);
    [CATransaction commit];
}

@end

static void lg_styleAmbientBackdropHost(UIView *hostView) {
    if (!hostView || hostView.bounds.size.width < 100.0 || hostView.bounds.size.height < 100.0) return;

    @synchronized (gMountedAmbientHosts) {
        [gMountedAmbientHosts addObject:hostView];
    }

    LGChatListAmbientView *ambient = objc_getAssociatedObject(hostView, kLGChatListAmbientKey);
    LGConfig *cfg = [LGConfig shared];

    if (!cfg.customUIEnabled) {
        ambient.hidden = YES;
        return;
    }

    UIView *safeAmbientHost = lg_safeSubviewHost(hostView);
    if (!ambient) {
        ambient = [[LGChatListAmbientView alloc] initWithFrame:safeAmbientHost.bounds];
        ambient.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(hostView, kLGChatListAmbientKey, ambient, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [safeAmbientHost insertSubview:ambient atIndex:0];
    } else if (ambient.superview != safeAmbientHost) {
        [safeAmbientHost insertSubview:ambient atIndex:0];
    } else {
        [safeAmbientHost sendSubviewToBack:ambient];
    }

    ambient.hidden = NO;
    if (!CGRectEqualToRect(ambient.frame, safeAmbientHost.bounds)) {
        ambient.frame = safeAmbientHost.bounds;
    }

    // Clear solid container backgrounds (and narrow margin strips on ItemListController) so glass cards refract Monet orbs!
    hostView.backgroundColor = [UIColor clearColor];
    for (UIView *sub in safeAmbientHost.subviews) {
        if (sub == ambient) continue;
        if (sub.bounds.size.height > hostView.bounds.size.height * 0.6) {
            sub.backgroundColor = [UIColor clearColor];
            for (UIView *nested in sub.subviews) {
                if (nested.bounds.size.height > hostView.bounds.size.height * 0.6) {
                    if (nested.bounds.size.width <= 36.0) {
                        nested.backgroundColor = [UIColor clearColor];
                        nested.layer.opacity = 0.0f;
                    } else {
                        nested.backgroundColor = [UIColor clearColor];
                    }
                }
            }
        }
    }

    LGMaterialYouPalette *palette = [LGMaterialYouPalette currentPaletteForTraitCollection:hostView.traitCollection];
    [ambient refreshWithPalette:palette mode:cfg.visualMode];
}

// Styles Settings section containers (PeerInfoScreenItemSectionContainerNode & ProfileInfoCardView)
static void lg_styleSettingsSectionCardView(id cardNodeOrView, UIView *cardView) {
    if (!cardView || cardView.bounds.size.width < 80.0 || cardView.bounds.size.height < 36.0) return;

    @synchronized (gMountedSectionCards) {
        [gMountedSectionCards addObject:(cardNodeOrView ?: cardView)];
    }

    LGLiquidGlassView *card = objc_getAssociatedObject(cardView, kLGChatListCardKey);
    LGConfig *cfg = [LGConfig shared];

    if (!cfg.customUIEnabled) {
        card.hidden = YES;
        [LGSwiftBridge setGenericListItemNativeChromeHidden:NO forNode:(cardNodeOrView ?: cardView)];
        return;
    }

    [LGSwiftBridge setGenericListItemNativeChromeHidden:YES forNode:(cardNodeOrView ?: cardView)];
    cardView.backgroundColor = [UIColor clearColor];

    BOOL isPureGlass = (cfg.visualMode == LGVisualModeLiquidGlassFocus);
    BOOL isPureM3    = (cfg.visualMode == LGVisualModeMaterialYouFocus);
    LGSurfaceRole role = isPureM3 ? LGSurfaceRoleMaterialTonal : LGSurfaceRoleLiquidChrome;

    UIView *safeCardHost = lg_safeSubviewHost(cardView);
    if (!card) {
        card = [[LGLiquidGlassView alloc] initWithRole:role cornerRadius:24.0 interactive:NO];
        card.userInteractionEnabled = NO;
        objc_setAssociatedObject(cardView, kLGChatListCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [safeCardHost insertSubview:card atIndex:0];
    } else if (card.superview != safeCardHost) {
        [safeCardHost insertSubview:card atIndex:0];
    } else {
        [safeCardHost sendSubviewToBack:card];
    }

    CGRect targetFrame = safeCardHost.bounds;
    card.hidden = NO;
    if (!CGRectEqualToRect(card.frame, targetFrame)) {
        card.frame = targetFrame;
    }

    CGFloat h = targetFrame.size.height;
    CGFloat roundT = fmin(fmax(cfg.interfaceRoundness, 0.0), 1.0);
    CGFloat maxCardR = fmin(26.0, h * 0.5);
    CGFloat radius = 8.0 + (maxCardR - 8.0) * roundT;

    NSString *stamp = [NSString stringWithFormat:@"sec_%llu_%ld_%.2f_%.1f_%.1f_%ld",
                       (unsigned long long)gConfigGeneration,
                       (long)cfg.visualMode,
                       radius,
                       targetFrame.size.width,
                       h,
                       (long)cardView.traitCollection.userInterfaceStyle];
    NSString *prevStamp = objc_getAssociatedObject(cardView, kLGChatListStampKey);
    if (![stamp isEqualToString:prevStamp]) {
        objc_setAssociatedObject(cardView, kLGChatListStampKey, stamp, OBJC_ASSOCIATION_COPY_NONATOMIC);
        LGMaterialYouPalette *p = [LGMaterialYouPalette currentPaletteForTraitCollection:cardView.traitCollection];
        card.role = role;
        card.cornerRadius = radius;

        if (isPureM3) {
            card.customTonalFill = p.surfaceContainerLow;
            card.customOutlineColor = [p.outlineVariant colorWithAlphaComponent:(p.isDark ? 0.38 : 0.45)];
        } else if (isPureGlass) {
            card.customTonalFill = nil;
            card.customGlassTint = nil;
            card.customOutlineColor = [UIColor colorWithWhite:1.0 alpha:(p.isDark ? 0.24 : 0.52)];
        } else {
            // Hybrid: M3 card geometry scaled by interfaceRoundness + real Liquid Glass material
            card.customTonalFill = nil;
            card.customGlassTint = [p.surfaceContainerHigh colorWithAlphaComponent:0.14 * cfg.glassBlurIntensity];
            card.customOutlineColor = [UIColor colorWithWhite:1.0 alpha:(p.isDark ? 0.26 : 0.54)];
        }
        [card refreshAppearance];
    }
}

static void lg_tintEmbeddedControlsInView(UIView *root, LGMaterialYouPalette *palette, BOOL isPureGlass) {
    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:[UISwitch class]]) {
            UISwitch *sw = (UISwitch *)sub;
            // In Liquid Glass mode, nil restores iOS 27's native green crystal switch; in M3/Hybrid, Monet primary!
            sw.onTintColor = isPureGlass ? nil : palette.primary;
        } else if ([sub isKindOfClass:[UISlider class]]) {
            UISlider *sl = (UISlider *)sub;
            sl.minimumTrackTintColor = isPureGlass ? nil : palette.primary;
        } else if (sub.subviews.count > 0 && ![sub isKindOfClass:[LGLiquidGlassView class]]) {
            lg_tintEmbeddedControlsInView(sub, palette, isPureGlass);
        }
    }
}

// Styles sub-settings rows (ItemList*ItemNode), Contacts rows (ContactsPeerItemNode), and Calls rows (CallListCallItemNode)
static void lg_styleGenericListRowNode(id itemNode, UIView *itemView, BOOL allowNeighborRefresh) {
    if (!itemNode || !itemView || itemView.bounds.size.width < 120.0 || itemView.bounds.size.height < 36.0) {
        return;
    }

    @synchronized (gMountedGenericRowNodes) {
        [gMountedGenericRowNodes addObject:itemNode];
    }
    objc_setAssociatedObject(itemView, kLGStyledRowMarkerKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    LGLiquidGlassView *card = objc_getAssociatedObject(itemView, kLGChatListCardKey);
    LGConfig *cfg = [LGConfig shared];

    if (!cfg.customUIEnabled) {
        card.hidden = YES;
        [LGSwiftBridge setGenericListItemNativeChromeHidden:NO forNode:itemNode];
        return;
    }

    [LGSwiftBridge setGenericListItemNativeChromeHidden:YES forNode:itemNode];
    itemView.backgroundColor = [UIColor clearColor];

    // Detect vertical adjacency with neighboring styled rows in the same list section
    BOOL hasAbove = NO;
    BOOL hasBelow = NO;
    UIView *aboveNeighbor = nil;
    UIView *belowNeighbor = nil;
    CGRect myFrame = itemView.frame;
    UIView *parent = itemView.superview;
    if (parent) {
        for (UIView *sib in parent.subviews) {
            if (sib == itemView || sib.isHidden || sib.alpha < 0.05) continue;
            if (!objc_getAssociatedObject(sib, kLGStyledRowMarkerKey)) continue;
            CGRect sf = sib.frame;
            if (fabs(CGRectGetMaxY(sf) - CGRectGetMinY(myFrame)) <= 4.5) {
                hasAbove = YES;
                aboveNeighbor = sib;
            } else if (fabs(CGRectGetMinY(sf) - CGRectGetMaxY(myFrame)) <= 4.5) {
                hasBelow = YES;
                belowNeighbor = sib;
            }
        }
    }

    BOOL isPureGlass = (cfg.visualMode == LGVisualModeLiquidGlassFocus);
    BOOL isPureM3    = (cfg.visualMode == LGVisualModeMaterialYouFocus);
    LGSurfaceRole role = isPureM3 ? LGSurfaceRoleMaterialTonal : LGSurfaceRoleLiquidChrome;

    UIView *safeItemHost = lg_safeSubviewHost(itemView);
    if (!card) {
        card = [[LGLiquidGlassView alloc] initWithRole:role cornerRadius:20.0 interactive:NO];
        card.userInteractionEnabled = NO;
        objc_setAssociatedObject(itemView, kLGChatListCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [safeItemHost insertSubview:card atIndex:0];
    } else if (card.superview != safeItemHost) {
        [safeItemHost insertSubview:card atIndex:0];
    } else {
        [safeItemHost sendSubviewToBack:card];
    }

    CGFloat hInset = (myFrame.origin.x >= 8.0) ? 0.0 : 10.0;
    CGFloat vInset = isPureGlass ? 2.0 : 1.0;
    CGRect targetFrame = CGRectInset(safeItemHost.bounds, hInset, vInset);
    card.hidden = NO;
    if (!CGRectEqualToRect(card.frame, targetFrame)) {
        card.frame = targetFrame;
    }

    CGFloat roundT = fmin(fmax(cfg.interfaceRoundness, 0.0), 1.0);
    CGFloat maxRowR = fmin(26.0, targetFrame.size.height * 0.5);
    CGFloat outerR = 8.0 + (maxRowR - 8.0) * roundT;
    CGFloat innerR = 4.0 + 6.0 * roundT;

    NSInteger slotMask = (hasAbove ? 1 : 0) | (hasBelow ? 2 : 0);
    NSString *stamp = [NSString stringWithFormat:@"row_%llu_%ld_%ld_%.2f_%.1f_%.1f_%ld",
                       (unsigned long long)gConfigGeneration,
                       (long)cfg.visualMode,
                       (long)slotMask,
                       roundT,
                       targetFrame.size.width,
                       targetFrame.size.height,
                       (long)itemView.traitCollection.userInterfaceStyle];
    NSString *prevStamp = objc_getAssociatedObject(itemView, kLGChatListStampKey);
    if (![stamp isEqualToString:prevStamp]) {
        objc_setAssociatedObject(itemView, kLGChatListStampKey, stamp, OBJC_ASSOCIATION_COPY_NONATOMIC);
        LGMaterialYouPalette *p = [LGMaterialYouPalette currentPaletteForTraitCollection:itemView.traitCollection];
        card.role = role;

        if (isPureGlass) {
            card.cornerRadius = outerR;
            card.customTonalFill = nil;
            card.customGlassTint = nil;
            card.customOutlineColor = [UIColor colorWithWhite:1.0 alpha:(p.isDark ? 0.22 : 0.50)];
        } else {
            CGFloat topR = hasAbove ? innerR : outerR;
            CGFloat botR = hasBelow ? innerR : outerR;
            [card setCornerRadiiTopLeft:topR topRight:topR bottomRight:botR bottomLeft:botR];

            if (isPureM3) {
                card.customTonalFill = p.surfaceContainerLow;
                card.customOutlineColor = [p.outlineVariant colorWithAlphaComponent:(p.isDark ? 0.35 : 0.45)];
            } else {
                card.customTonalFill = nil;
                card.customGlassTint = [p.surfaceContainerHigh colorWithAlphaComponent:0.13 * cfg.glassBlurIntensity];
                card.customOutlineColor = [UIColor colorWithWhite:1.0 alpha:(p.isDark ? 0.25 : 0.52)];
            }
        }
        [card refreshAppearance];
        lg_tintEmbeddedControlsInView(safeItemHost, p, isPureGlass);

        if (allowNeighborRefresh) {
            if (aboveNeighbor) {
                id aboveNode = lg_nodeFromDisplayView(aboveNeighbor);
                if (aboveNode) lg_styleGenericListRowNode(aboveNode, aboveNeighbor, NO);
            }
            if (belowNeighbor) {
                id belowNode = lg_nodeFromDisplayView(belowNeighbor);
                if (belowNode) lg_styleGenericListRowNode(belowNode, belowNeighbor, NO);
            }
        }
    }
}

static void lg_styleChatListItemNode(id itemNode, UIView *itemView) {
    if (!itemNode || !itemView || itemView.bounds.size.width < 120.0 || itemView.bounds.size.height < 42.0) {
        return;
    }

    @synchronized (gMountedChatListNodes) {
        [gMountedChatListNodes addObject:itemNode];
    }

    LGLiquidGlassView *card = objc_getAssociatedObject(itemView, kLGChatListCardKey);
    LGConfig *cfg = [LGConfig shared];

    if (!cfg.customUIEnabled) {
        card.hidden = YES;
        [LGSwiftBridge setChatListItemNativeChromeHidden:NO forItemNode:itemNode];
        return;
    }

    [LGSwiftBridge setChatListItemNativeChromeHidden:YES forItemNode:itemNode];

    NSInteger rowMask = [LGSwiftBridge extractChatListRowMaskFromItemNode:itemNode];
    BOOL isFirst = (rowMask >= 0) && ((rowMask & 1) != 0);
    BOOL isLast  = (rowMask >= 0) && ((rowMask & 2) != 0);
    BOOL isPinned = (rowMask >= 0) && ((rowMask & 4) != 0);
    BOOL nextIsPinned = (rowMask >= 0) && ((rowMask & 8) != 0);

    BOOL isPureGlass = (cfg.visualMode == LGVisualModeLiquidGlassFocus);
    BOOL isPureM3    = (cfg.visualMode == LGVisualModeMaterialYouFocus);
    LGSurfaceRole role = isPureM3 ? LGSurfaceRoleMaterialTonal : LGSurfaceRoleLiquidChrome;

    UIView *safeItemHost = lg_safeSubviewHost(itemView);
    if (!card) {
        card = [[LGLiquidGlassView alloc] initWithRole:role cornerRadius:20.0 interactive:NO];
        card.userInteractionEnabled = NO;
        objc_setAssociatedObject(itemView, kLGChatListCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [safeItemHost insertSubview:card atIndex:0];
    } else if (card.superview != safeItemHost) {
        [safeItemHost insertSubview:card atIndex:0];
    } else {
        [safeItemHost sendSubviewToBack:card];
    }

    CGFloat vInset = isPureGlass ? 2.5 : 1.2;
    CGRect targetFrame = CGRectInset(safeItemHost.bounds, 8.0, vInset);
    card.hidden = NO;
    if (!CGRectEqualToRect(card.frame, targetFrame)) {
        card.frame = targetFrame;
    }

    CGFloat roundT = fmin(fmax(cfg.interfaceRoundness, 0.0), 1.0);
    CGFloat maxRowR = fmin(28.0, targetFrame.size.height * 0.46);
    CGFloat outerR = 8.0 + (maxRowR - 8.0) * roundT;
    CGFloat innerR = 4.0 + 6.0 * roundT;

    NSString *stamp = [NSString stringWithFormat:@"%llu_%ld_%ld_%.2f_%.1f_%.1f_%ld",
                       (unsigned long long)gConfigGeneration,
                       (long)cfg.visualMode,
                       (long)rowMask,
                       roundT,
                       targetFrame.size.width,
                       targetFrame.size.height,
                       (long)itemView.traitCollection.userInterfaceStyle];
    NSString *prevStamp = objc_getAssociatedObject(itemView, kLGChatListStampKey);
    if (![stamp isEqualToString:prevStamp]) {
        objc_setAssociatedObject(itemView, kLGChatListStampKey, stamp, OBJC_ASSOCIATION_COPY_NONATOMIC);
        LGMaterialYouPalette *p = [LGMaterialYouPalette currentPaletteForTraitCollection:itemView.traitCollection];
        card.role = role;

        if (isPureGlass) {
            card.cornerRadius = outerR;
            card.customTonalFill = nil;
            card.customGlassTint = isPinned
                ? [p.primary colorWithAlphaComponent:0.16 * cfg.glassBlurIntensity]
                : nil;
            card.customOutlineColor = [UIColor colorWithWhite:1.0 alpha:(p.isDark ? 0.22 : 0.50)];
        } else {
            CGFloat topR = isFirst ? outerR : innerR;
            CGFloat botR = (isLast || (isPinned && !nextIsPinned)) ? outerR : innerR;
            [card setCornerRadiiTopLeft:topR topRight:topR bottomRight:botR bottomLeft:botR];

            if (isPureM3) {
                card.customTonalFill = isPinned ? p.secondaryContainer : p.surfaceContainerLow;
                card.customOutlineColor = [p.outlineVariant colorWithAlphaComponent:(p.isDark ? 0.35 : 0.45)];
            } else {
                card.customTonalFill = nil;
                card.customGlassTint = isPinned
                    ? [p.primary colorWithAlphaComponent:0.22 * cfg.glassBlurIntensity]
                    : [p.surfaceContainerHigh colorWithAlphaComponent:0.12 * cfg.glassBlurIntensity];
                card.customOutlineColor = [UIColor colorWithWhite:1.0 alpha:(p.isDark ? 0.25 : 0.52)];
            }
        }
        [card refreshAppearance];
    }
}

#pragma mark - 6. Telegram 13.5 Chat Message Bubbles (100% Real Glass in LiquidGlass & Hybrid, Tonal in M3)

static void lg_styleChatBubbleBackdropView(UIView *backdropView) {
    if (!backdropView) return;
    @synchronized (gMountedBackdropViews) {
        [gMountedBackdropViews addObject:backdropView];
    }
    BOOL hideBackdrop = [LGConfig shared].customUIEnabled;
    backdropView.alpha = hideBackdrop ? 0.0 : 1.0;
    backdropView.hidden = hideBackdrop;
}

static void lg_styleChatBubbleBackgroundNode(id bgNode, UIView *bgView) {
    if (!bgView || bgView.bounds.size.width < 8.0 || bgView.bounds.size.height < 8.0) return;
    if (bgNode) {
        @synchronized (gMountedBgNodes) {
            [gMountedBgNodes addObject:bgNode];
        }
    }

    UIView *safeBgHost = lg_safeSubviewHost(bgView);
    LGLiquidGlassView *glass = objc_getAssociatedObject(bgView, kLGGlassOverlayKey);

    if (![LGConfig shared].customUIEnabled) {
        glass.hidden = YES;
        for (UIView *sub in safeBgHost.subviews) {
            if (sub != glass) {
                sub.hidden = NO;
                sub.alpha = 1.0;
            }
        }
        for (CALayer *sublayer in safeBgHost.layer.sublayers) {
            if (glass == nil || sublayer != glass.layer) {
                sublayer.opacity = 1.0f;
            }
        }
        return;
    }

    LGConfig *cfg = [LGConfig shared];
    NSInteger mask = [LGSwiftBridge extractBubbleMaskFromBackgroundNode:bgNode];
    if (mask == -2) {
        glass.hidden = YES;
        return;
    }

    BOOL isOutgoing = (mask >= 0)
        ? ((mask & 1) != 0)
        : (bgView.superview && CGRectGetMidX(bgView.frame) > CGRectGetMidX(bgView.superview.bounds));
    BOOL mergedTop = (mask >= 0) && ((mask & 2) != 0);
    BOOL mergedBottom = (mask >= 0) && ((mask & 4) != 0);

    BOOL isPureM3 = (cfg.visualMode == LGVisualModeMaterialYouFocus);
    BOOL isPureGlass = (cfg.visualMode == LGVisualModeLiquidGlassFocus);
    LGSurfaceRole role = isPureM3 ? LGSurfaceRoleMaterialTonal : LGSurfaceRoleLiquidChrome;

    if (!glass) {
        glass = [[LGLiquidGlassView alloc] initWithRole:role cornerRadius:cfg.bubbleCornerRadius interactive:NO];
        glass.userInteractionEnabled = NO;
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(bgView, kLGGlassOverlayKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [safeBgHost addSubview:glass];
    }

    for (UIView *sub in safeBgHost.subviews) {
        if (sub != glass) {
            sub.hidden = YES;
        }
    }
    for (CALayer *sublayer in safeBgHost.layer.sublayers) {
        if (sublayer != glass.layer) {
            sublayer.opacity = 0.0f;
        }
    }

    CGRect targetFrame = safeBgHost.bounds;
    glass.hidden = NO;
    if (!CGRectEqualToRect(glass.frame, targetFrame)) {
        glass.frame = targetFrame;
    }
    [safeBgHost bringSubviewToFront:glass];

    NSString *stamp = [NSString stringWithFormat:@"%llu_%ld_%ld_%d_%.1f_%.1f_%ld",
                       (unsigned long long)gConfigGeneration,
                       (long)cfg.visualMode,
                       (long)mask,
                       (int)isOutgoing,
                       targetFrame.size.width,
                       targetFrame.size.height,
                       (long)bgView.traitCollection.userInterfaceStyle];
    NSString *prevStamp = objc_getAssociatedObject(bgView, kLGGlassStateStampKey);
    if (![stamp isEqualToString:prevStamp]) {
        objc_setAssociatedObject(bgView, kLGGlassStateStampKey, stamp, OBJC_ASSOCIATION_COPY_NONATOMIC);
        LGMaterialYouPalette *palette = [LGMaterialYouPalette currentPaletteForTraitCollection:bgView.traitCollection];
        glass.role = role;

        CGFloat R = cfg.bubbleCornerRadius;
        BOOL useAsymmetricM3 = (!isPureGlass) && cfg.expressiveAsymmetricCorners;
        if (useAsymmetricM3) {
            CGFloat r = 6.0;
            if (isOutgoing) {
                CGFloat tr = mergedTop ? r : R;
                CGFloat br = mergedBottom ? r : (mergedTop ? R : r);
                [glass setCornerRadiiTopLeft:R topRight:tr bottomRight:br bottomLeft:R];
            } else {
                CGFloat tl = mergedTop ? r : R;
                CGFloat bl = mergedBottom ? r : (mergedTop ? R : r);
                [glass setCornerRadiiTopLeft:tl topRight:R bottomRight:R bottomLeft:bl];
            }
        } else {
            glass.cornerRadius = R;
        }

        if (isPureM3) {
            glass.customGlassTint = nil;
            glass.customTonalFill = isOutgoing ? palette.outgoingBubbleFill : palette.incomingBubbleFill;
            glass.customOutlineColor = [palette.outlineVariant colorWithAlphaComponent:(palette.isDark ? 0.35 : 0.45)];
        } else if (isPureGlass) {
            glass.customTonalFill = nil;
            glass.customGlassTint = isOutgoing
                ? [palette.primary colorWithAlphaComponent:0.18 * cfg.glassBlurIntensity]
                : nil;
            glass.customOutlineColor = [UIColor colorWithWhite:1.0 alpha:(palette.isDark ? 0.28 : 0.54)];
        } else {
            // Hybrid: Material 3 Expressive shapes + real Liquid Glass material!
            glass.customTonalFill = nil;
            glass.customGlassTint = isOutgoing
                ? [palette.primary colorWithAlphaComponent:0.24 * cfg.glassBlurIntensity]
                : [palette.surfaceContainerHigh colorWithAlphaComponent:0.10 * cfg.glassBlurIntensity];
            glass.customOutlineColor = [UIColor colorWithWhite:1.0 alpha:(palette.isDark ? 0.28 : 0.52)];
        }
        [glass refreshAppearance];
    }
}

static void lg_decorateBubbleItemNode(id bubbleNode, UIView *bubbleView) {
    if (!bubbleNode || !bubbleView || bubbleView.bounds.size.width < 20.0) return;

    @synchronized (gMountedBubbleNodes) {
        [gMountedBubbleNodes addObject:bubbleNode];
    }

    BOOL customUI = [LGConfig shared].customUIEnabled;
    id backdropNode = [LGSwiftBridge extractBackdropNodeFromBubbleNode:bubbleNode];
    if (backdropNode) {
        UIView *bdView = lg_viewFromNode(backdropNode);
        if (bdView) {
            lg_styleChatBubbleBackdropView(bdView);
        }
    }
    CALayer *shadowLayer = [LGSwiftBridge extractShadowLayerFromBubbleNode:bubbleNode];
    if (shadowLayer) {
        shadowLayer.opacity = customUI ? 0.0f : 1.0f;
    }
    id bgNode = [LGSwiftBridge extractBackgroundNodeFromBubbleNode:bubbleNode];
    if (bgNode) {
        UIView *bgView = lg_viewFromNode(bgNode);
        if (bgView) {
            lg_styleChatBubbleBackgroundNode(bgNode, bgView);
        }
    }

    LGBubbleExtractedInfo *info = [LGSwiftBridge extractMessageInfoFromNode:bubbleNode];
    if (!info || info.messageId <= 0) {
        LGBubbleStatusBadgeView *oldBadge = objc_getAssociatedObject(bubbleView, kLGBubbleBadgeKey);
        oldBadge.hidden = YES;
        return;
    }

    int32_t msgId = info.messageId;
    NSString *peerKey = info.peerKey.length > 0 ? info.peerKey : @"tg_chat";

    // Record snapshot ONLY when message is not mid-stream (e.g. PendingProcessingMessageAttribute)
    if (info.text.length > 0 && !info.isStreamingPending && [LGConfig shared].editHistoryEnabled) {
        [[LGMessageVault shared] recordSnapshotForMessage:msgId
                                                  peerKey:peerKey
                                                     text:info.text
                                             mediaSummary:nil
                                                timestamp:info.timestamp > 0 ? (NSTimeInterval)info.timestamp : [[NSDate date] timeIntervalSince1970]];
    }

    BOOL isDel = [[LGMessageVault shared] isMessageDeletedAnyScope:msgId];
    // IMPORTANT: Show edit badge ONLY when LiquidGram itself captured >= 2 distinct text snapshots!
    // Never guess or mark messages whose change history is unknown.
    NSUInteger edits = [[LGMessageVault shared] editCountForMessage:msgId peerKey:peerKey];

    LGBubbleStatusBadgeView *badge = objc_getAssociatedObject(bubbleView, kLGBubbleBadgeKey);
    if (!isDel && edits == 0) {
        badge.hidden = YES;
        return;
    }

    UIView *safeBubbleHost = lg_safeSubviewHost(bubbleView);
    if (!badge) {
        badge = [[LGBubbleStatusBadgeView alloc] initWithFrame:CGRectZero];
        [badge addTarget:[LGInteractionCoordinator class]
                  action:@selector(handleBadgeTap:)
        forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(bubbleView, kLGBubbleBadgeKey, badge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [safeBubbleHost addSubview:badge];
    }

    badge.hidden = NO;
    badge.messageId = msgId;
    badge.peerKey = peerKey;
    objc_setAssociatedObject(badge, kLGBubbleTextCacheKey, info.text, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [badge configureWithDeleted:isDel editCount:edits];
    CGSize sz = [badge intrinsicBadgeSize];
    badge.frame = CGRectMake(fmax(12.0, safeBubbleHost.bounds.size.width - sz.width - 18.0),
                             2.0,
                             sz.width,
                             sz.height);
    [safeBubbleHost bringSubviewToFront:badge];
}

static void lg_refreshAllMountedSurfaces(void) {
    NSArray *bubbles = nil;
    @synchronized (gMountedBubbleNodes) { bubbles = [gMountedBubbleNodes allObjects]; }
    for (id node in bubbles) {
        UIView *v = lg_viewFromNode(node);
        if (v && v.window) lg_decorateBubbleItemNode(node, v);
    }

    NSArray *backdrops = nil;
    @synchronized (gMountedBackdropViews) { backdrops = [gMountedBackdropViews allObjects]; }
    for (UIView *bdView in backdrops) {
        lg_styleChatBubbleBackdropView(bdView);
    }

    NSArray *bgs = nil;
    @synchronized (gMountedBgNodes) { bgs = [gMountedBgNodes allObjects]; }
    for (id bgNode in bgs) {
        UIView *v = lg_viewFromNode(bgNode);
        if (v && v.window) lg_styleChatBubbleBackgroundNode(bgNode, v);
    }

    NSArray *ambientHosts = nil;
    @synchronized (gMountedAmbientHosts) { ambientHosts = [gMountedAmbientHosts allObjects]; }
    for (UIView *hv in ambientHosts) {
        if (hv.window) lg_styleAmbientBackdropHost(hv);
    }

    NSArray *chatRows = nil;
    @synchronized (gMountedChatListNodes) { chatRows = [gMountedChatListNodes allObjects]; }
    for (id rowNode in chatRows) {
        UIView *v = lg_viewFromNode(rowNode);
        if (v && v.window) lg_styleChatListItemNode(rowNode, v);
    }

    NSArray *genericRows = nil;
    @synchronized (gMountedGenericRowNodes) { genericRows = [gMountedGenericRowNodes allObjects]; }
    for (id rowNode in genericRows) {
        UIView *v = lg_viewFromNode(rowNode);
        if (v && v.window) lg_styleGenericListRowNode(rowNode, v, NO);
    }

    NSArray *sectionCards = nil;
    @synchronized (gMountedSectionCards) { sectionCards = [gMountedSectionCards allObjects]; }
    for (id obj in sectionCards) {
        UIView *v = [obj isKindOfClass:[UIView class]] ? (UIView *)obj : lg_viewFromNode(obj);
        if (v && v.window) lg_styleSettingsSectionCardView(obj, v);
    }

    NSArray *glassBgs = nil;
    @synchronized (gMountedGlassBgViews) { glassBgs = [gMountedGlassBgViews allObjects]; }
    for (UIView *gb in glassBgs) {
        if (gb.window) lg_styleGlassBackgroundView(gb);
    }

    NSArray *lenses = nil;
    @synchronized (gMountedLiquidLensViews) { lenses = [gMountedLiquidLensViews allObjects]; }
    for (UIView *lv in lenses) {
        if (lv.window) lg_styleLiquidLensTabBarView(lv);
    }

    NSArray *settingsTargets = nil;
    @synchronized (gMountedSettingsTargets) { settingsTargets = [gMountedSettingsTargets allObjects]; }
    for (id target in settingsTargets) {
        lg_syncSettingsEntryRowInTarget(target);
    }
}

static void lg_tryExtractWallpaperSeed(UIView *wallpaperView) {
    if (!wallpaperView || ![LGConfig shared].extractSeedFromWallpaper) return;
    for (UIView *sub in wallpaperView.subviews) {
        if ([sub isKindOfClass:[UIImageView class]]) {
            UIImage *img = ((UIImageView *)sub).image;
            if (img && img != gLastSampledWallpaperImage) {
                gLastSampledWallpaperImage = img;
                UIColor *seed = [LGMaterialYouPalette extractDominantSeedFromImage:img];
                if (seed) {
                    [[LGConfig shared] updateDynamicWallpaperSeed:seed];
                }
                break;
            }
        }
    }
}

#pragma mark - 7. Display & Chrome Layout Hooks (Entire Telegram 13.5 App)

static void (*orig_ASDisplayViewLayoutSubviews)(UIView *, SEL) = NULL;

static void hook_ASDisplayViewLayoutSubviews(UIView *self, SEL _cmd) {
    if (orig_ASDisplayViewLayoutSubviews) {
        orig_ASDisplayViewLayoutSubviews(self, _cmd);
    }
    if (![NSThread isMainThread]) return;

    id node = lg_nodeFromDisplayView(self);
    if (!node) return;
    const char *clsName = object_getClassName(node);
    if (!clsName) return;

    if (strstr(clsName, "ChatMessageBubbleBackdrop") != NULL) {
        lg_styleChatBubbleBackdropView(self);
    } else if (strstr(clsName, "ChatMessageBackground") != NULL &&
               strstr(clsName, "Tear") == NULL &&
               strstr(clsName, "Shadow") == NULL) {
        lg_styleChatBubbleBackgroundNode(node, self);
    } else if (strstr(clsName, "ChatMessageBubbleItemNode") != NULL &&
               strstr(clsName, "ContentContainer") == NULL &&
               strstr(clsName, "Button") == NULL &&
               strstr(clsName, "Contours") == NULL) {
        lg_decorateBubbleItemNode(node, self);
    } else if (strstr(clsName, "WallpaperBackgroundNode") != NULL) {
        lg_tryExtractWallpaperSeed(self);
    } else if (strstr(clsName, "ChatListItemNode") != NULL &&
               strstr(clsName, "AuthorNode") == NULL &&
               strstr(clsName, "TopicItemNode") == NULL) {
        lg_styleChatListItemNode(node, self);
    } else if ((strstr(clsName, "ChatListNode") != NULL &&
                strstr(clsName, "Interaction") == NULL &&
                strstr(clsName, "Activities") == NULL) ||
               strstr(clsName, "ContactListNode") != NULL ||
               strstr(clsName, "CallListControllerNode") != NULL) {
        lg_styleAmbientBackdropHost(self);
    } else if (strstr(clsName, "PeerInfoScreenNode") != NULL) {
        lg_styleAmbientBackdropHost(self);
        lg_scheduleSettingsSyncForPeerInfoNode(node);
    } else if (strstr(clsName, "PeerInfoScreenItemSectionContainerNode") != NULL) {
        lg_styleSettingsSectionCardView(node, self);
        UIView *cur = self.superview;
        for (int depth = 0; depth < 4 && cur != nil; depth++) {
            id parentNode = lg_nodeFromDisplayView(cur);
            if (parentNode && strstr(object_getClassName(parentNode), "PeerInfoScreenNode") != NULL) {
                lg_scheduleSettingsSyncForPeerInfoNode(parentNode);
                break;
            }
            cur = cur.superview;
        }
    } else if (strstr(clsName, "PeerInfoScrollNode") != NULL) {
        self.backgroundColor = [UIColor clearColor];
        UIView *cur = self.superview;
        for (int depth = 0; depth < 4 && cur != nil; depth++) {
            id parentNode = lg_nodeFromDisplayView(cur);
            if (parentNode && strstr(object_getClassName(parentNode), "PeerInfoScreenNode") != NULL) {
                lg_scheduleSettingsSyncForPeerInfoNode(parentNode);
                break;
            }
            cur = cur.superview;
        }
    } else if (strstr(clsName, "ItemListDisclosureItemNode") != NULL ||
               strstr(clsName, "ItemListSwitchItemNode") != NULL ||
               strstr(clsName, "ItemListActionItemNode") != NULL ||
               strstr(clsName, "ItemListCheckboxItemNode") != NULL ||
               strstr(clsName, "ItemListTextWithLabelItemNode") != NULL ||
               strstr(clsName, "ContactsPeerItemNode") != NULL ||
               strstr(clsName, "ContactListActionItemNode") != NULL ||
               strstr(clsName, "CallListCallItemNode") != NULL) {
        lg_styleGenericListRowNode(node, self, YES);
    }
}

static void (*orig_ItemListControllerNodeViewLayoutSubviews)(UIView *, SEL) = NULL;
static void hook_ItemListControllerNodeViewLayoutSubviews(UIView *self, SEL _cmd) {
    if (orig_ItemListControllerNodeViewLayoutSubviews) {
        orig_ItemListControllerNodeViewLayoutSubviews(self, _cmd);
    }
    if ([NSThread isMainThread]) {
        [LGSwiftBridge setItemListControllerOverlaysHidden:[LGConfig shared].customUIEnabled forView:self];
        lg_styleAmbientBackdropHost(self);
    }
}

static void (*orig_SettingsScreenV2LayoutSubviews)(UIView *, SEL) = NULL;
static void hook_SettingsScreenV2LayoutSubviews(UIView *self, SEL _cmd) {
    if (orig_SettingsScreenV2LayoutSubviews) {
        orig_SettingsScreenV2LayoutSubviews(self, _cmd);
    }
    if ([NSThread isMainThread]) {
        lg_styleAmbientBackdropHost(self);
    }
}

static void (*orig_ProfileSectionStackSetFrame)(UIView *, SEL, CGRect) = NULL;
static void (*orig_ProfileSectionStackLayoutSubviews)(UIView *, SEL) = NULL;

static void hook_ProfileSectionStackSetFrame(UIView *self, SEL _cmd, CGRect frame) {
    if (orig_ProfileSectionStackSetFrame) {
        orig_ProfileSectionStackSetFrame(self, _cmd, frame);
    }
    if ([NSThread isMainThread]) {
        UIView *weakView = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            lg_syncSettingsEntryRowInTarget(weakView);
        });
    }
}

static void hook_ProfileSectionStackLayoutSubviews(UIView *self, SEL _cmd) {
    if (orig_ProfileSectionStackLayoutSubviews) {
        orig_ProfileSectionStackLayoutSubviews(self, _cmd);
    }
    if ([NSThread isMainThread]) {
        lg_syncSettingsEntryRowInTarget(self);
    }
}

static void (*orig_ChatListV2PageLayoutSubviews)(UIView *, SEL) = NULL;
static void hook_ChatListV2PageLayoutSubviews(UIView *self, SEL _cmd) {
    if (orig_ChatListV2PageLayoutSubviews) {
        orig_ChatListV2PageLayoutSubviews(self, _cmd);
    }
    if ([NSThread isMainThread]) {
        lg_styleAmbientBackdropHost(self);
    }
}

static void (*orig_GlassBgSetFrame)(UIView *, SEL, CGRect) = NULL;
static void hook_GlassBgSetFrame(UIView *self, SEL _cmd, CGRect frame) {
    if (orig_GlassBgSetFrame) {
        orig_GlassBgSetFrame(self, _cmd, frame);
    }
    if ([NSThread isMainThread]) {
        lg_styleGlassBackgroundView(self);
    }
}

static void (*orig_GlassBgSetBounds)(UIView *, SEL, CGRect) = NULL;
static void hook_GlassBgSetBounds(UIView *self, SEL _cmd, CGRect bounds) {
    if (orig_GlassBgSetBounds) {
        orig_GlassBgSetBounds(self, _cmd, bounds);
    }
    if ([NSThread isMainThread]) {
        lg_styleGlassBackgroundView(self);
    }
}

static void (*orig_VEVLayoutSubviews)(UIVisualEffectView *, SEL) = NULL;
static void hook_VEVLayoutSubviews(UIVisualEffectView *self, SEL _cmd) {
    if (orig_VEVLayoutSubviews) {
        orig_VEVLayoutSubviews(self, _cmd);
    }
    if (gGlassBgViewClass != Nil && [NSThread isMainThread]) {
        UIView *p1 = self.superview;
        UIView *p2 = p1 ? p1.superview : nil;
        if (p2 && object_getClass(p2) == gGlassBgViewClass) {
            lg_styleGlassBackgroundView(p2);
        }
    }
}

static void (*orig_VEVSetEffect)(UIVisualEffectView *, SEL, UIVisualEffect *) = NULL;
static void hook_VEVSetEffect(UIVisualEffectView *self, SEL _cmd, UIVisualEffect *effect) {
    if (orig_VEVSetEffect) {
        orig_VEVSetEffect(self, _cmd, effect);
    }
    if (!gIsMutatingGlassBgEffect && effect != nil && gGlassBgViewClass != Nil && [NSThread isMainThread]) {
        UIView *p1 = self.superview;
        UIView *p2 = p1 ? p1.superview : nil;
        if (p2 && object_getClass(p2) == gGlassBgViewClass) {
            objc_setAssociatedObject(p2, kLGGlassBgStampKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
            lg_styleGlassBackgroundView(p2);
        }
    }
}

static void (*orig_LiquidLensLayoutSubviews)(UIView *, SEL) = NULL;
static void hook_LiquidLensLayoutSubviews(UIView *self, SEL _cmd) {
    if (orig_LiquidLensLayoutSubviews) {
        orig_LiquidLensLayoutSubviews(self, _cmd);
    }
    if ([NSThread isMainThread]) {
        lg_styleLiquidLensTabBarView(self);
    }
}

static void lg_installDisplayHooksIfNeeded(void) {
    if (!orig_ASDisplayViewLayoutSubviews) {
        Class displayViewCls = objc_getClass("_ASDisplayView");
        if (displayViewCls) {
            orig_ASDisplayViewLayoutSubviews = (void (*)(UIView *, SEL))lg_swizzleInstanceMethod(
                displayViewCls,
                @selector(layoutSubviews),
                (IMP)hook_ASDisplayViewLayoutSubviews
            );
        }
    }

    if (!orig_ASDisplayLayerSetPosition) {
        Class displayLayerCls = objc_getClass("_ASDisplayLayer");
        if (displayLayerCls) {
            orig_ASDisplayLayerSetPosition = (void (*)(CALayer *, SEL, CGPoint))lg_swizzleInstanceMethod(
                displayLayerCls,
                @selector(setPosition:),
                (IMP)hook_ASDisplayLayerSetPosition
            );
        }
    }

    if (!orig_ASScrollViewSetContentSize) {
        Class asScrollCls = objc_getClass("ASScrollView");
        if (asScrollCls) {
            orig_ASScrollViewSetContentSize = (void (*)(UIScrollView *, SEL, CGSize))lg_swizzleInstanceMethod(
                asScrollCls,
                @selector(setContentSize:),
                (IMP)hook_ASScrollViewSetContentSize
            );
        }
    }

    if (!orig_ItemListControllerNodeViewLayoutSubviews) {
        Class itemListViewCls = objc_getClass("_TtC10ItemListUI26ItemListControllerNodeView");
        if (itemListViewCls) {
            orig_ItemListControllerNodeViewLayoutSubviews = (void (*)(UIView *, SEL))lg_swizzleInstanceMethod(
                itemListViewCls,
                @selector(layoutSubviews),
                (IMP)hook_ItemListControllerNodeViewLayoutSubviews
            );
        }
    }

    if (!orig_SettingsScreenV2LayoutSubviews) {
        Class settingsV2Cls = objc_getClass("_TtCC13ProfileScreen23SettingsScreenComponent4View");
        if (settingsV2Cls) {
            orig_SettingsScreenV2LayoutSubviews = (void (*)(UIView *, SEL))lg_swizzleInstanceMethod(
                settingsV2Cls,
                @selector(layoutSubviews),
                (IMP)hook_SettingsScreenV2LayoutSubviews
            );
        }
    }

    if (!orig_ProfileSectionStackSetFrame) {
        Class stackCls = objc_getClass("_TtC13ProfileScreen23ProfileSectionStackView");
        if (stackCls) {
            orig_ProfileSectionStackSetFrame = (void (*)(UIView *, SEL, CGRect))lg_swizzleInstanceMethod(
                stackCls,
                @selector(setFrame:),
                (IMP)hook_ProfileSectionStackSetFrame
            );
            orig_ProfileSectionStackLayoutSubviews = (void (*)(UIView *, SEL))lg_swizzleInstanceMethod(
                stackCls,
                @selector(layoutSubviews),
                (IMP)hook_ProfileSectionStackLayoutSubviews
            );
        }
    }

    if (!orig_ProfileInfoCardSetFrame) {
        Class cardCls = objc_getClass("_TtC13ProfileScreen19ProfileInfoCardView");
        if (cardCls) {
            orig_ProfileInfoCardSetFrame = (void (*)(UIView *, SEL, CGRect))lg_swizzleInstanceMethod(
                cardCls,
                @selector(setFrame:),
                (IMP)hook_ProfileInfoCardSetFrame
            );
        }
    }

    if (!orig_ChatListV2PageLayoutSubviews) {
        Class chatV2PageCls = objc_getClass("_TtC16ChatListV2Screen18ChatListV2PageView");
        if (chatV2PageCls) {
            orig_ChatListV2PageLayoutSubviews = (void (*)(UIView *, SEL))lg_swizzleInstanceMethod(
                chatV2PageCls,
                @selector(layoutSubviews),
                (IMP)hook_ChatListV2PageLayoutSubviews
            );
        }
    }

    if (!gGlassBgViewClass) {
        gGlassBgViewClass = objc_getClass("_TtC24GlassBackgroundComponent19GlassBackgroundView");
        if (gGlassBgViewClass) {
            orig_GlassBgSetFrame = (void (*)(UIView *, SEL, CGRect))lg_swizzleInstanceMethod(
                gGlassBgViewClass,
                @selector(setFrame:),
                (IMP)hook_GlassBgSetFrame
            );
            orig_GlassBgSetBounds = (void (*)(UIView *, SEL, CGRect))lg_swizzleInstanceMethod(
                gGlassBgViewClass,
                @selector(setBounds:),
                (IMP)hook_GlassBgSetBounds
            );
        }
    }

    if (!orig_VEVLayoutSubviews) {
        orig_VEVLayoutSubviews = (void (*)(UIVisualEffectView *, SEL))lg_swizzleInstanceMethod(
            [UIVisualEffectView class],
            @selector(layoutSubviews),
            (IMP)hook_VEVLayoutSubviews
        );
        orig_VEVSetEffect = (void (*)(UIVisualEffectView *, SEL, UIVisualEffect *))lg_swizzleInstanceMethod(
            [UIVisualEffectView class],
            @selector(setEffect:),
            (IMP)hook_VEVSetEffect
        );
    }

    if (!orig_LiquidLensLayoutSubviews) {
        Class lensCls = objc_getClass("_TtC10LiquidLens14LiquidLensView");
        if (lensCls) {
            orig_LiquidLensLayoutSubviews = (void (*)(UIView *, SEL))lg_swizzleInstanceMethod(
                lensCls,
                @selector(layoutSubviews),
                (IMP)hook_LiquidLensLayoutSubviews
            );
        }
    }
}

#pragma mark - 8. Lightweight Lazy Hook Installer on First Event (No Toast, No Long-Press Trigger)

static void (*orig_UIApplicationSendEvent)(UIApplication *, SEL, UIEvent *) = NULL;

static void hook_UIApplicationSendEvent(UIApplication *self, SEL _cmd, UIEvent *event) {
    lg_installDisplayHooksIfNeeded();
    if (orig_UIApplicationSendEvent) {
        orig_UIApplicationSendEvent(self, _cmd, event);
    }
}

#pragma mark - Tweak Constructor

__attribute__((constructor))
static void LiquidGramInitialize(void) {
    @autoreleasepool {
        [LGSideloadFix install];

        gMountedBubbleNodes     = [NSHashTable weakObjectsHashTable];
        gMountedBgNodes         = [NSHashTable weakObjectsHashTable];
        gMountedBackdropViews   = [NSHashTable weakObjectsHashTable];
        gMountedChatListNodes   = [NSHashTable weakObjectsHashTable];
        gMountedGenericRowNodes = [NSHashTable weakObjectsHashTable];
        gMountedSectionCards    = [NSHashTable weakObjectsHashTable];
        gMountedAmbientHosts    = [NSHashTable weakObjectsHashTable];
        gMountedSettingsTargets = [NSHashTable weakObjectsHashTable];
        gMountedGlassBgViews    = [NSHashTable weakObjectsHashTable];
        gMountedLiquidLensViews = [NSHashTable weakObjectsHashTable];
        (void)[LGConfig shared];

        lg_installMTProtoHooks(NO);
        lg_installDisplayHooksIfNeeded();

        orig_UIApplicationSendEvent = (void (*)(UIApplication *, SEL, UIEvent *))lg_swizzleInstanceMethod(
            [UIApplication class],
            @selector(sendEvent:),
            (IMP)hook_UIApplicationSendEvent
        );

        [[NSNotificationCenter defaultCenter] addObserverForName:LGMessageVaultDidUpdateNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(__unused NSNotification *note) {
            lg_refreshAllMountedSurfaces();
        }];

        [[NSNotificationCenter defaultCenter] addObserverForName:LGConfigDidChangeNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(__unused NSNotification *note) {
            gConfigGeneration++;
            lg_refreshAllMountedSurfaces();
        }];

        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(__unused NSNotification *note) {
            lg_installMTProtoHooks(YES);
            lg_installDisplayHooksIfNeeded();
        }];

        if (@available(iOS 13.0, *)) {
            [[NSNotificationCenter defaultCenter] addObserverForName:UISceneDidActivateNotification
                                                              object:nil
                                                               queue:[NSOperationQueue mainQueue]
                                                          usingBlock:^(__unused NSNotification *note) {
                lg_installMTProtoHooks(YES);
                lg_installDisplayHooksIfNeeded();
            }];
        }
    }
}
