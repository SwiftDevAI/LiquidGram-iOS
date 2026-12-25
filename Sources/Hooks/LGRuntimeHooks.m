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

static const void *kLGGlassOverlayKey    = &kLGGlassOverlayKey;
static const void *kLGGlassStateStampKey = &kLGGlassStateStampKey;
static const void *kLGBubbleBadgeKey     = &kLGBubbleBadgeKey;
static const void *kLGBubbleTextCacheKey = &kLGBubbleTextCacheKey;

static NSHashTable *gMountedBubbleNodes   = nil;
static NSHashTable *gMountedBgNodes       = nil;
static NSHashTable *gMountedBackdropViews = nil;
static uint64_t gConfigGeneration         = 1;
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

#pragma mark - 1. MTProto Network & RPC Anti-Delete / Anti-Edit Hooks (MtProtoKit + RustNetworkEngine Serialization)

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
    return nil; // 100% passthrough to Telegram's NativeWindow underneath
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

#pragma mark - 3. Telegram 13.5 _ASDisplayView Liquid Glass x Material You Chat Bubble & Badge Hooks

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
    // Hide Telegram 13.5's opaque gradient ChatMessageBubbleBackdrop when LiquidGram custom UI is active
    // so our iOS 26/27 UIGlassEffect lens directly refracts the real animated chat wallpaper!
    backdropView.alpha = [LGConfig shared].customUIEnabled ? 0.0 : 1.0;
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
    BOOL isOutgoing = (mask >= 0)
        ? ((mask & 1) != 0)
        : (bgView.superview && CGRectGetMidX(bgView.frame) > CGRectGetMidX(bgView.superview.bounds));
    BOOL mergedTop = (mask >= 0) && ((mask & 2) != 0);
    BOOL mergedBottom = (mask >= 0) && ((mask & 4) != 0);

    LGSurfaceRole role = isOutgoing ? LGSurfaceRoleMaterialTonal : LGSurfaceRoleLiquidChrome;
    if (cfg.visualMode == LGVisualModeLiquidGlassFocus) {
        role = LGSurfaceRoleLiquidChrome;
    } else if (cfg.visualMode == LGVisualModeMaterialYouFocus) {
        role = LGSurfaceRoleMaterialTonal;
    }

    if (!glass) {
        glass = [[LGLiquidGlassView alloc] initWithRole:role cornerRadius:cfg.bubbleCornerRadius interactive:NO];
        glass.userInteractionEnabled = NO;
        objc_setAssociatedObject(bgView, kLGGlassOverlayKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [bgView addSubview:glass];
    }

    // Hide Telegram's opaque solid/gradient bubble imageView & outlineImageNode underneath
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

    CGRect targetFrame = CGRectInset(bgView.bounds, 1.0, 0.5);
    glass.hidden = NO;
    if (!CGRectEqualToRect(glass.frame, targetFrame)) {
        glass.frame = targetFrame;
    }
    [bgView bringSubviewToFront:glass];

    NSString *stamp = [NSString stringWithFormat:@"%llu_%ld_%ld_%d_%.1f_%.1f_%ld",
                       (unsigned long long)gConfigGeneration,
                       (long)role,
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
        if (cfg.expressiveAsymmetricCorners) {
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

        if (role == LGSurfaceRoleMaterialTonal) {
            glass.customTonalFill = isOutgoing ? palette.outgoingBubbleFill : palette.incomingBubbleFill;
            glass.customOutlineColor = [palette.outlineVariant colorWithAlphaComponent:(palette.isDark ? 0.35 : 0.45)];
        } else {
            glass.customTonalFill = nil;
            glass.customOutlineColor = nil;
        }
        [glass refreshAppearance];
    }
}

static void lg_decorateBubbleItemNode(id bubbleNode, UIView *bubbleView) {
    if (!bubbleNode || !bubbleView || bubbleView.bounds.size.width < 20.0) return;

    @synchronized (gMountedBubbleNodes) {
        [gMountedBubbleNodes addObject:bubbleNode];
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

static void lg_refreshAllMountedBubbles(void) {
    NSArray *snapshot = nil;
    @synchronized (gMountedBubbleNodes) {
        snapshot = [gMountedBubbleNodes allObjects];
    }
    for (id node in snapshot) {
        UIView *v = lg_viewFromNode(node);
        if (v && v.window) {
            lg_decorateBubbleItemNode(node, v);
        }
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
}

#pragma mark - 4. Unblockable Touch Monitor in -[UIApplication sendEvent:] (Settings Tab Hold + 2-Finger Hold)

static void (*orig_UIApplicationSendEvent)(UIApplication *, SEL, UIEvent *) = NULL;
static BOOL gHoldArmed = NO;
static int gHoldMode = 0; // 1 = Settings tab 1-finger hold, 2 = 2-finger hold anywhere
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
        // MUST RUN FIRST before UIApplicationMain: fixes sideloaded App Group, Keychain & CloudKit _os_crash!
        [LGSideloadFix install];

        gMountedBubbleNodes   = [NSHashTable weakObjectsHashTable];
        gMountedBgNodes       = [NSHashTable weakObjectsHashTable];
        gMountedBackdropViews = [NSHashTable weakObjectsHashTable];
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
            lg_refreshAllMountedBubbles();
        }];

        [[NSNotificationCenter defaultCenter] addObserverForName:LGConfigDidChangeNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(__unused NSNotification *note) {
            gConfigGeneration++;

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
