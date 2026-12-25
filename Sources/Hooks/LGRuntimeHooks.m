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
#import "../UI/LGExpressiveHostingFactory.h"

static const void *kLGGlassOverlayKey        = &kLGGlassOverlayKey;
static const void *kLGGlassStateStampKey     = &kLGGlassStateStampKey;
static const void *kLGBubbleBadgeKey         = &kLGBubbleBadgeKey;
static const void *kLGBubbleTextCacheKey     = &kLGBubbleTextCacheKey;
static const void *kLGChatListCardKey        = &kLGChatListCardKey;
static const void *kLGChatListStampKey       = &kLGChatListStampKey;
static const void *kLGChatListAmbientKey     = &kLGChatListAmbientKey;
static const void *kLGSettingsEntryRowKey    = &kLGSettingsEntryRowKey;

static NSHashTable *gMountedBubbleNodes      = nil;
static NSHashTable *gMountedBgNodes          = nil;
static NSHashTable *gMountedBackdropViews    = nil;
static NSHashTable *gMountedChatListNodes    = nil;
static NSHashTable *gMountedChatListHosts    = nil;
static NSHashTable *gMountedSettingsTargets  = nil;

static uint64_t gConfigGeneration            = 1;
static __weak UIImage *gLastSampledWallpaperImage = nil;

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

#pragma mark - 2. Passthrough M3 Expressive Launch Snackbar Window & Badge Tap Router

@interface LGPassthroughToastWindow : UIWindow
@property (nonatomic, weak, nullable) UIView *toastView;
@end

@implementation LGPassthroughToastWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *tv = self.toastView;
    if (tv && !tv.isHidden && tv.alpha > 0.1) {
        CGPoint pt = [self convertPoint:point toView:tv];
        if ([tv pointInside:pt withEvent:event]) {
            UIView *deep = [tv hitTest:pt withEvent:event];
            return deep ?: tv;
        }
    }
    return nil;
}
@end

static LGPassthroughToastWindow *gToastWindow = nil;

@interface LGInteractionCoordinator : NSObject
+ (instancetype)shared;
+ (void)handleBadgeTap:(LGBubbleStatusBadgeView *)badge;
- (void)dismissToastWindow;
- (void)handleToastTap;
- (void)showLaunchToastOnce;
@end

@implementation LGInteractionCoordinator

+ (instancetype)shared {
    static LGInteractionCoordinator *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[LGInteractionCoordinator alloc] init];
    });
    return inst;
}

+ (void)handleBadgeTap:(LGBubbleStatusBadgeView *)badge {
    NSString *cachedText = objc_getAssociatedObject(badge, kLGBubbleTextCacheKey);
    [LGEditHistorySheet presentForMessageId:badge.messageId
                                    peerKey:badge.peerKey
                                  channelId:badge.channelId
                                currentText:cachedText
                                     fromVC:nil];
}

- (void)dismissToastWindow {
    LGPassthroughToastWindow *win = gToastWindow;
    if (!win) return;
    UIView *tv = win.toastView;
    [UIView animateWithDuration:0.22 animations:^{
        tv.alpha = 0.0;
        tv.transform = CGAffineTransformMakeTranslation(0, 16);
    } completion:^(__unused BOOL done) {
        [tv removeFromSuperview];
        if (gToastWindow == win) {
            gToastWindow.hidden = YES;
            gToastWindow.windowScene = nil;
            gToastWindow = nil;
        }
    }];
}

- (void)handleToastTap {
    if (gToastWindow) {
        gToastWindow.hidden = YES;
        gToastWindow.windowScene = nil;
        gToastWindow = nil;
    }
    [LGSettingsViewController presentFromTopMostController];
}

- (void)showLaunchToastOnce {
    static BOOL shownOnce = NO;
    if (shownOnce) return;

    UIWindowScene *activeScene = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            if (ws.activationState == UISceneActivationStateForegroundActive) {
                activeScene = ws;
                break;
            }
            if (!activeScene) activeScene = ws;
        }
    }
    if (!activeScene) return;
    shownOnce = YES;

    LGPassthroughToastWindow *win = [[LGPassthroughToastWindow alloc] initWithWindowScene:activeScene];
    win.frame = activeScene.coordinateSpace.bounds;
    win.backgroundColor = [UIColor clearColor];
    win.windowLevel = UIWindowLevelStatusBar - 2.0;
    UIViewController *rootVC = [[UIViewController alloc] init];
    rootVC.view.backgroundColor = [UIColor clearColor];
    win.rootViewController = rootVC;
    win.hidden = NO;
    gToastWindow = win;

    __weak typeof(self) weakSelf = self;
    UIView *snackbar = [LGExpressiveHostingFactory
        makeLaunchSnackbarViewWithOnOpenStudio:^{
            [weakSelf handleToastTap];
        }
        onDismiss:^{
            [weakSelf dismissToastWindow];
        }
    ];
    snackbar.translatesAutoresizingMaskIntoConstraints = NO;
    snackbar.alpha = 0.0;
    snackbar.transform = CGAffineTransformMakeTranslation(0, 24);
    win.toastView = snackbar;

    [rootVC.view addSubview:snackbar];

    [NSLayoutConstraint activateConstraints:@[
        [snackbar.bottomAnchor constraintEqualToAnchor:rootVC.view.safeAreaLayoutGuide.bottomAnchor constant:-64.0],
        [snackbar.centerXAnchor constraintEqualToAnchor:rootVC.view.centerXAnchor],
        [snackbar.widthAnchor constraintLessThanOrEqualToAnchor:rootVC.view.widthAnchor constant:-8.0]
    ]];

    [UIView animateWithDuration:0.34 delay:0.15 usingSpringWithDamping:0.80 initialSpringVelocity:0.6 options:0 animations:^{
        snackbar.alpha = 1.0;
        snackbar.transform = CGAffineTransformIdentity;
    } completion:^(__unused BOOL finished) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (gToastWindow == win) {
                [weakSelf dismissToastWindow];
            }
        });
    }];
}

@end

#pragma mark - 3. «Настройки LiquidGram» Button Directly Below «Мой профиль» in Telegram Settings

static UIView *lg_viewFromNode(id node);

@interface LGSettingsEntryRowView : UIControl
@property (nonatomic, strong) LGLiquidGlassView *surfaceView;
@property (nonatomic, strong) UIView *iconBadge;
@property (nonatomic, strong) UIImageView *iconGlyph;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIView *modePill;
@property (nonatomic, strong) UILabel *modeLabel;
@property (nonatomic, strong) UIImageView *chevronView;
- (void)refreshAppearanceWithCornerRadius:(CGFloat)radius;
@end

@implementation LGSettingsEntryRowView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];

        _surfaceView = [[LGLiquidGlassView alloc] initWithRole:LGSurfaceRoleLiquidChrome cornerRadius:16.0 interactive:YES];
        _surfaceView.userInteractionEnabled = NO;
        [self addSubview:_surfaceView];

        _iconBadge = [[UIView alloc] init];
        _iconBadge.userInteractionEnabled = NO;
        _iconBadge.layer.cornerCurve = kCACornerCurveContinuous;
        _iconBadge.layer.cornerRadius = 8.0;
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
        [self refreshAppearanceWithCornerRadius:16.0];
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

- (void)refreshAppearanceWithCornerRadius:(CGFloat)radius {
    LGConfig *cfg = [LGConfig shared];
    LGMaterialYouPalette *p = [LGMaterialYouPalette currentPaletteForTraitCollection:self.traitCollection];

    BOOL isM3 = (cfg.visualMode == LGVisualModeMaterialYouFocus);
    BOOL isGlass = (cfg.visualMode == LGVisualModeLiquidGlassFocus);

    _surfaceView.role = isM3 ? LGSurfaceRoleMaterialTonal : LGSurfaceRoleLiquidChrome;
    _surfaceView.cornerRadius = radius;
    if (isM3) {
        _surfaceView.customTonalFill = p.surfaceContainerLow;
        _surfaceView.customOutlineColor = [p.outlineVariant colorWithAlphaComponent:0.45];
    } else {
        _surfaceView.customTonalFill = nil;
        _surfaceView.customGlassTint = isGlass
            ? [p.primary colorWithAlphaComponent:0.10]
            : [p.primary colorWithAlphaComponent:0.18];
        _surfaceView.customOutlineColor = [UIColor colorWithWhite:1.0 alpha:(p.isDark ? 0.25 : 0.55)];
    }
    [_surfaceView refreshAppearance];

    _iconBadge.backgroundColor = p.primary;
    _iconGlyph.tintColor = p.onPrimary;
    _titleLabel.textColor = p.onSurface;

    _modeLabel.text = isGlass ? @"Glass" : (isM3 ? @"Material 3" : @"Гибрид");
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

    CGFloat titleX = 61.0;
    CGFloat titleW = fmax(40.0, pillX - 8.0 - titleX);
    _titleLabel.frame = CGRectMake(titleX, 0.0, titleW, b.size.height);
}

@end

static void lg_syncSettingsEntryRowInTarget(id targetNodeOrView) {
    if (!targetNodeOrView) return;

    id anchor = [LGSwiftBridge findMyProfileAnchorInSettingsNodeOrView:targetNodeOrView];
    UIView *myProfileView = [anchor isKindOfClass:[UIView class]] ? (UIView *)anchor : lg_viewFromNode(anchor);
    if (!myProfileView || !myProfileView.superview) {
        if ([targetNodeOrView isKindOfClass:[UIView class]]) {
            LGSettingsEntryRowView *existing = objc_getAssociatedObject(targetNodeOrView, kLGSettingsEntryRowKey);
            existing.hidden = YES;
        }
        return;
    }

    UIView *container = myProfileView.superview;
    CGRect mpFrame = myProfileView.frame;
    if (mpFrame.size.width < 80.0 || mpFrame.size.height < 30.0) {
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

    if (myProfileView.isHidden || myProfileView.alpha < 0.05) {
        entryRow.hidden = YES;
        return;
    }

    BOOL isV2Stack = (strstr(object_getClassName(container), "ProfileSectionStackView") != NULL);
    CGFloat rowH = fmin(fmax(mpFrame.size.height, 50.0), 56.0);
    CGFloat gap = isV2Stack ? 14.0 : 12.0;
    CGFloat deltaY = rowH + gap;

    CGFloat mpMaxY = CGRectGetMaxY(mpFrame);

    // Geometric idempotency check: find closest sibling section below myProfileView.
    // If minBelowY < mpMaxY + rowH - 2, Telegram just placed sections unshifted -> open the 64pt slot once!
    CGFloat minBelowY = CGFLOAT_MAX;
    for (UIView *sub in container.subviews) {
        if (sub == myProfileView || sub == entryRow || sub.isHidden || sub.alpha < 0.02) continue;
        if (sub.bounds.size.height < 10.0) continue;
        if (sub.frame.origin.y >= mpMaxY - 2.0) {
            if (sub.frame.origin.y < minBelowY) {
                minBelowY = sub.frame.origin.y;
            }
        }
    }

    if (minBelowY < mpMaxY + rowH - 2.0) {
        CGFloat maxShiftedBottom = mpMaxY + deltaY;
        for (UIView *sub in container.subviews) {
            if (sub == myProfileView || sub == entryRow) continue;
            if (sub.frame.origin.y >= mpMaxY - 2.0) {
                CGRect f = sub.frame;
                f.origin.y += deltaY;
                sub.frame = f;
                if (CGRectGetMaxY(f) > maxShiftedBottom) {
                    maxShiftedBottom = CGRectGetMaxY(f);
                }
            }
        }
        if ([container isKindOfClass:[UIScrollView class]]) {
            UIScrollView *sv = (UIScrollView *)container;
            if (sv.contentSize.height > 0.0 && sv.contentSize.height < maxShiftedBottom + 24.0) {
                sv.contentSize = CGSizeMake(sv.contentSize.width, sv.contentSize.height + deltaY);
            }
        } else if (isV2Stack) {
            CGRect sf = container.frame;
            if (sf.size.height < maxShiftedBottom) {
                sf.size.height = maxShiftedBottom;
                container.frame = sf;
            }
        }
    }

    CGFloat cardX = (mpFrame.origin.x >= 8.0) ? mpFrame.origin.x : (isV2Stack ? 0.0 : 16.0);
    CGFloat cardW = (mpFrame.origin.x >= 8.0 || isV2Stack)
        ? mpFrame.size.width
        : fmax(120.0, container.bounds.size.width - 32.0);
    CGFloat cornerR = isV2Stack ? 26.0 : (mpFrame.origin.x >= 8.0 ? 14.0 : 14.0);

    CGRect targetFrame = CGRectMake(cardX, mpMaxY + gap, cardW, rowH);
    entryRow.hidden = NO;
    entryRow.alpha = myProfileView.alpha;
    if (!CGRectEqualToRect(entryRow.frame, targetFrame)) {
        entryRow.frame = targetFrame;
    }
    [entryRow refreshAppearanceWithCornerRadius:cornerR];
    [container bringSubviewToFront:entryRow];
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

#pragma mark - 4. Chat List Liquid Glass & Material 3 Expressive Styling (ChatListItemNode + ChatListV2 / ChatListNode)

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

static void lg_styleChatListBackdropHost(UIView *hostView) {
    if (!hostView || hostView.bounds.size.width < 100.0 || hostView.bounds.size.height < 100.0) return;

    @synchronized (gMountedChatListHosts) {
        [gMountedChatListHosts addObject:hostView];
    }

    LGChatListAmbientView *ambient = objc_getAssociatedObject(hostView, kLGChatListAmbientKey);
    LGConfig *cfg = [LGConfig shared];

    if (!cfg.customUIEnabled) {
        ambient.hidden = YES;
        return;
    }

    if (!ambient) {
        ambient = [[LGChatListAmbientView alloc] initWithFrame:hostView.bounds];
        ambient.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(hostView, kLGChatListAmbientKey, ambient, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [hostView insertSubview:ambient atIndex:0];
    } else if (ambient.superview != hostView) {
        [hostView insertSubview:ambient atIndex:0];
    } else {
        [hostView sendSubviewToBack:ambient];
    }

    ambient.hidden = NO;
    if (!CGRectEqualToRect(ambient.frame, hostView.bounds)) {
        ambient.frame = hostView.bounds;
    }

    // Clear solid table/list container background so Liquid Glass chat cards refract the Monet ambient orbs!
    hostView.backgroundColor = [UIColor clearColor];
    for (UIView *sub in hostView.subviews) {
        if (sub != ambient && sub.bounds.size.height > hostView.bounds.size.height * 0.6) {
            sub.backgroundColor = [UIColor clearColor];
        }
    }

    LGMaterialYouPalette *palette = [LGMaterialYouPalette currentPaletteForTraitCollection:hostView.traitCollection];
    [ambient refreshWithPalette:palette mode:cfg.visualMode];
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

    if (!card) {
        card = [[LGLiquidGlassView alloc] initWithRole:role cornerRadius:20.0 interactive:NO];
        card.userInteractionEnabled = NO;
        objc_setAssociatedObject(itemView, kLGChatListCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [itemView insertSubview:card atIndex:0];
    } else {
        [itemView sendSubviewToBack:card];
    }

    CGFloat vInset = isPureGlass ? 2.5 : 1.2;
    CGRect targetFrame = CGRectInset(itemView.bounds, 8.0, vInset);
    card.hidden = NO;
    if (!CGRectEqualToRect(card.frame, targetFrame)) {
        card.frame = targetFrame;
    }

    NSString *stamp = [NSString stringWithFormat:@"%llu_%ld_%ld_%.1f_%.1f_%ld",
                       (unsigned long long)gConfigGeneration,
                       (long)cfg.visualMode,
                       (long)rowMask,
                       targetFrame.size.width,
                       targetFrame.size.height,
                       (long)itemView.traitCollection.userInterfaceStyle];
    NSString *prevStamp = objc_getAssociatedObject(itemView, kLGChatListStampKey);
    if (![stamp isEqualToString:prevStamp]) {
        objc_setAssociatedObject(itemView, kLGChatListStampKey, stamp, OBJC_ASSOCIATION_COPY_NONATOMIC);
        LGMaterialYouPalette *p = [LGMaterialYouPalette currentPaletteForTraitCollection:itemView.traitCollection];
        card.role = role;

        if (isPureGlass) {
            // Pure Apple iOS 27 Liquid Glass floating chat plates
            card.cornerRadius = 20.0;
            card.customTonalFill = nil;
            card.customGlassTint = isPinned
                ? [p.primary colorWithAlphaComponent:0.16 * cfg.glassBlurIntensity]
                : nil;
            card.customOutlineColor = [UIColor colorWithWhite:1.0 alpha:(p.isDark ? 0.22 : 0.50)];
        } else {
            // Material 3 Expressive & Hybrid: M3 grouped section shapes (22pt outer / 6pt inner seams)!
            CGFloat outerR = 22.0;
            CGFloat innerR = 6.0;
            CGFloat topR = isFirst ? outerR : innerR;
            CGFloat botR = (isLast || (isPinned && !nextIsPinned)) ? outerR : innerR;
            [card setCornerRadiiTopLeft:topR topRight:topR bottomRight:botR bottomLeft:botR];

            if (isPureM3) {
                card.customTonalFill = isPinned ? p.secondaryContainer : p.surfaceContainerLow;
                card.customOutlineColor = [p.outlineVariant colorWithAlphaComponent:(p.isDark ? 0.35 : 0.45)];
            } else {
                // Hybrid: M3 grouped shapes + Liquid Glass material!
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

#pragma mark - 5. Telegram 13.5 Chat Message Bubbles (100% Real Glass in LiquidGlass & Hybrid, Tonal in M3)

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

    LGLiquidGlassView *glass = objc_getAssociatedObject(bgView, kLGGlassOverlayKey);

    if (![LGConfig shared].customUIEnabled) {
        glass.hidden = YES;
        for (UIView *sub in bgView.subviews) {
            if (sub != glass) {
                sub.hidden = NO;
                sub.alpha = 1.0;
            }
        }
        for (CALayer *sublayer in bgView.layer.sublayers) {
            if (glass == nil || sublayer != glass.layer) {
                sublayer.opacity = 1.0f;
            }
        }
        return;
    }

    LGConfig *cfg = [LGConfig shared];
    NSInteger mask = [LGSwiftBridge extractBubbleMaskFromBackgroundNode:bgNode];
    if (mask == -2) {
        // Explicit ChatMessageBackgroundType.none (unbubbled sticker / round video): do NOT draw a box!
        glass.hidden = YES;
        return;
    }

    BOOL isOutgoing = (mask >= 0)
        ? ((mask & 1) != 0)
        : (bgView.superview && CGRectGetMidX(bgView.frame) > CGRectGetMidX(bgView.superview.bounds));
    BOOL mergedTop = (mask >= 0) && ((mask & 2) != 0);
    BOOL mergedBottom = (mask >= 0) && ((mask & 4) != 0);

    // Material rule:
    // - LGVisualModeLiquidGlassFocus: ALL messages use Liquid Glass (LGSurfaceRoleLiquidChrome)
    // - LGVisualModeAlternatingHybrid: ALL messages use Liquid Glass material with Material 3 shapes!
    // - LGVisualModeMaterialYouFocus: ALL messages use opaque Material 3 tonal containers
    BOOL isPureM3 = (cfg.visualMode == LGVisualModeMaterialYouFocus);
    BOOL isPureGlass = (cfg.visualMode == LGVisualModeLiquidGlassFocus);
    LGSurfaceRole role = isPureM3 ? LGSurfaceRoleMaterialTonal : LGSurfaceRoleLiquidChrome;

    if (!glass) {
        glass = [[LGLiquidGlassView alloc] initWithRole:role cornerRadius:cfg.bubbleCornerRadius interactive:NO];
        glass.userInteractionEnabled = NO;
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(bgView, kLGGlassOverlayKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [bgView addSubview:glass];
    }

    // Hide Telegram's native bubble imageView & outlineImageNode underneath so UIGlassEffect is 100% pure crystal
    for (UIView *sub in bgView.subviews) {
        if (sub != glass) {
            sub.hidden = YES;
        }
    }
    for (CALayer *sublayer in bgView.layer.sublayers) {
        if (sublayer != glass.layer) {
            sublayer.opacity = 0.0f;
        }
    }

    CGRect targetFrame = bgView.bounds;
    glass.hidden = NO;
    if (!CGRectEqualToRect(glass.frame, targetFrame)) {
        glass.frame = targetFrame;
    }
    [bgView bringSubviewToFront:glass];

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

        // Shape rule:
        // - Hybrid & Material 3: Material 3 Expressive asymmetric grouped corners (24pt outer / 6pt inner)
        // - Pure Liquid Glass: Smooth symmetric Apple continuous glass corners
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
            // Hybrid: Material 3 shapes + Liquid Glass material!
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

    // Directly synchronize backgroundNode, backdropNode & shadowNode on EVERY bubble layout pass
    // so 100% of incoming and outgoing bubbles always render in real Liquid Glass / M3!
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

    if (info.text.length > 0 && [LGConfig shared].editHistoryEnabled) {
        [[LGMessageVault shared] recordSnapshotForMessage:msgId
                                                  peerKey:peerKey
                                                     text:info.text
                                             mediaSummary:nil
                                                timestamp:info.timestamp > 0 ? (NSTimeInterval)info.timestamp : [[NSDate date] timeIntervalSince1970]];
    }

    BOOL isDel = [[LGMessageVault shared] isMessageDeletedAnyScope:msgId];
    NSUInteger edits = [[LGMessageVault shared] editCountForMessage:msgId peerKey:peerKey];
    if (edits == 0 && info.isEditedInTelegram) {
        edits = 1;
    }

    LGBubbleStatusBadgeView *badge = objc_getAssociatedObject(bubbleView, kLGBubbleBadgeKey);
    if (!isDel && edits == 0) {
        badge.hidden = YES;
        return;
    }

    if (!badge) {
        badge = [[LGBubbleStatusBadgeView alloc] initWithFrame:CGRectZero];
        [badge addTarget:[LGInteractionCoordinator class]
                  action:@selector(handleBadgeTap:)
        forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(bubbleView, kLGBubbleBadgeKey, badge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [bubbleView addSubview:badge];
    }

    badge.hidden = NO;
    badge.messageId = msgId;
    badge.peerKey = peerKey;
    objc_setAssociatedObject(badge, kLGBubbleTextCacheKey, info.text, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [badge configureWithDeleted:isDel editCount:edits];
    CGSize sz = [badge intrinsicBadgeSize];
    badge.frame = CGRectMake(fmax(12.0, bubbleView.bounds.size.width - sz.width - 18.0),
                             2.0,
                             sz.width,
                             sz.height);
    [bubbleView bringSubviewToFront:badge];
}

static void lg_refreshAllMountedSurfaces(void) {
    NSArray *bubbles = nil;
    @synchronized (gMountedBubbleNodes) {
        bubbles = [gMountedBubbleNodes allObjects];
    }
    for (id node in bubbles) {
        UIView *v = lg_viewFromNode(node);
        if (v && v.window) {
            lg_decorateBubbleItemNode(node, v);
        }
    }

    NSArray *backdrops = nil;
    @synchronized (gMountedBackdropViews) {
        backdrops = [gMountedBackdropViews allObjects];
    }
    for (UIView *bdView in backdrops) {
        lg_styleChatBubbleBackdropView(bdView);
    }

    NSArray *bgs = nil;
    @synchronized (gMountedBgNodes) {
        bgs = [gMountedBgNodes allObjects];
    }
    for (id bgNode in bgs) {
        UIView *v = lg_viewFromNode(bgNode);
        if (v && v.window) {
            lg_styleChatBubbleBackgroundNode(bgNode, v);
        }
    }

    NSArray *chatHosts = nil;
    @synchronized (gMountedChatListHosts) {
        chatHosts = [gMountedChatListHosts allObjects];
    }
    for (UIView *hv in chatHosts) {
        if (hv.window) {
            lg_styleChatListBackdropHost(hv);
        }
    }

    NSArray *chatRows = nil;
    @synchronized (gMountedChatListNodes) {
        chatRows = [gMountedChatListNodes allObjects];
    }
    for (id rowNode in chatRows) {
        UIView *v = lg_viewFromNode(rowNode);
        if (v && v.window) {
            lg_styleChatListItemNode(rowNode, v);
        }
    }

    NSArray *settingsTargets = nil;
    @synchronized (gMountedSettingsTargets) {
        settingsTargets = [gMountedSettingsTargets allObjects];
    }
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

#pragma mark - 6. Layout Hooks (_ASDisplayView + ProfileSectionStackView + ChatListV2PageView)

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
    } else if (strstr(clsName, "ChatListNode") != NULL &&
               strstr(clsName, "Interaction") == NULL &&
               strstr(clsName, "Activities") == NULL) {
        lg_styleChatListBackdropHost(self);
    } else if (strstr(clsName, "PeerInfoScreenNode") != NULL) {
        lg_scheduleSettingsSyncForPeerInfoNode(node);
    } else if (strstr(clsName, "PeerInfoScreenItemSectionContainerNode") != NULL ||
               strstr(clsName, "PeerInfoScrollNode") != NULL) {
        // Walk up superview chain to locate enclosing PeerInfoScreenNode
        UIView *cur = self.superview;
        for (int depth = 0; depth < 4 && cur != nil; depth++) {
            id parentNode = lg_nodeFromDisplayView(cur);
            if (parentNode && strstr(object_getClassName(parentNode), "PeerInfoScreenNode") != NULL) {
                lg_scheduleSettingsSyncForPeerInfoNode(parentNode);
                break;
            }
            cur = cur.superview;
        }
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
        lg_styleChatListBackdropHost(self);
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
}

#pragma mark - 7. Unblockable Touch Monitor in -[UIApplication sendEvent:] (Settings Tab Hold + 2-Finger Hold)

static void (*orig_UIApplicationSendEvent)(UIApplication *, SEL, UIEvent *) = NULL;
static BOOL gHoldArmed = NO;
static int gHoldMode = 0;
static uint64_t gHoldGeneration = 0;
static CGPoint gHoldStartPt0 = {0, 0};
static CGPoint gHoldStartPt1 = {0, 0};
static __weak UITouch *gTrackedTouch0 = nil;
static __weak UITouch *gTrackedTouch1 = nil;

static CGPoint lg_screenPointForTouch(UITouch *touch, CGSize *outScreenSize) {
    UIWindow *w = touch.window;
    if (w && w.bounds.size.width > 0 && w.bounds.size.height > 0) {
        if (outScreenSize) *outScreenSize = w.bounds.size;
        return [touch locationInView:w];
    }
    if (outScreenSize) *outScreenSize = [UIScreen mainScreen].bounds.size;
    return [touch locationInView:nil];
}

static void hook_UIApplicationSendEvent(UIApplication *self, SEL _cmd, UIEvent *event) {
    lg_installDisplayHooksIfNeeded();

    if (event.type == UIEventTypeTouches && ![LGSettingsViewController isOverlayWindowActive]) {
        [[LGInteractionCoordinator shared] showLaunchToastOnce];

        NSSet<UITouch *> *allTouches = [event allTouches];
        NSMutableArray<UITouch *> *active = [NSMutableArray arrayWithCapacity:allTouches.count];
        for (UITouch *t in allTouches) {
            if (t.phase != UITouchPhaseEnded && t.phase != UITouchPhaseCancelled) {
                [active addObject:t];
            }
        }

        if (active.count == 0 || active.count > 2) {
            gHoldArmed = NO;
            gHoldMode = 0;
            gHoldGeneration++;
        } else if (active.count == 2) {
            UITouch *t0 = active[0];
            UITouch *t1 = active[1];
            CGSize sz = CGSizeZero;
            CGPoint p0 = lg_screenPointForTouch(t0, &sz);
            CGPoint p1 = lg_screenPointForTouch(t1, NULL);

            if (gHoldMode != 2) {
                gHoldArmed = YES;
                gHoldMode = 2;
                gTrackedTouch0 = t0;
                gTrackedTouch1 = t1;
                gHoldStartPt0 = p0;
                gHoldStartPt1 = p1;
                uint64_t expectedGen = ++gHoldGeneration;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.48 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    if (gHoldArmed && gHoldMode == 2 && gHoldGeneration == expectedGen) {
                        gHoldArmed = NO;
                        gHoldMode = 0;
                        gHoldGeneration++;
                        [LGSettingsViewController presentFromTopMostController];
                    }
                });
            } else if (gHoldArmed) {
                CGPoint cur0 = (t0 == gTrackedTouch0) ? p0 : p1;
                CGPoint cur1 = (t0 == gTrackedTouch0) ? p1 : p0;
                if (hypot(cur0.x - gHoldStartPt0.x, cur0.y - gHoldStartPt0.y) > 22.0 ||
                    hypot(cur1.x - gHoldStartPt1.x, cur1.y - gHoldStartPt1.y) > 22.0) {
                    gHoldArmed = NO;
                    gHoldGeneration++;
                }
            }
        } else if (active.count == 1) {
            UITouch *t = active[0];
            CGSize screenSz = CGSizeZero;
            CGPoint pt = lg_screenPointForTouch(t, &screenSz);

            if (gHoldMode == 2) {
                gHoldArmed = NO;
                gHoldMode = 0;
                gHoldGeneration++;
            }

            if (t.phase == UITouchPhaseBegan) {
                BOOL inBottomBar = (screenSz.height > 200.0 && pt.y >= screenSz.height - 106.0);
                BOOL inRightSettingsTab = (screenSz.width > 200.0 && pt.x >= screenSz.width * 0.70);
                if (inBottomBar && inRightSettingsTab) {
                    gHoldArmed = YES;
                    gHoldMode = 1;
                    gTrackedTouch0 = t;
                    gHoldStartPt0 = pt;
                    uint64_t expectedGen = ++gHoldGeneration;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.46 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        if (gHoldArmed && gHoldMode == 1 && gHoldGeneration == expectedGen) {
                            gHoldArmed = NO;
                            gHoldMode = 0;
                            gHoldGeneration++;
                            [LGSettingsViewController presentFromTopMostController];
                        }
                    });
                }
            } else if (gHoldArmed && gHoldMode == 1 && t.phase == UITouchPhaseMoved) {
                if (hypot(pt.x - gHoldStartPt0.x, pt.y - gHoldStartPt0.y) > 16.0) {
                    gHoldArmed = NO;
                    gHoldGeneration++;
                }
            }
        }
    }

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
        gMountedChatListHosts   = [NSHashTable weakObjectsHashTable];
        gMountedSettingsTargets = [NSHashTable weakObjectsHashTable];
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
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[LGInteractionCoordinator shared] showLaunchToastOnce];
            });
        }];

        if (@available(iOS 13.0, *)) {
            [[NSNotificationCenter defaultCenter] addObserverForName:UISceneDidActivateNotification
                                                              object:nil
                                                               queue:[NSOperationQueue mainQueue]
                                                          usingBlock:^(__unused NSNotification *note) {
                lg_installMTProtoHooks(YES);
                lg_installDisplayHooksIfNeeded();
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [[LGInteractionCoordinator shared] showLaunchToastOnce];
                });
            }];
        }
    }
}
