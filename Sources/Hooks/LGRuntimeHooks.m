#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>

#import "LGSwiftBridge.h"
#import "../Core/LGConfig.h"
#import "../Core/LGMessageVault.h"
#import "../Core/LGMTProtoInterceptor.h"
#import "../Theme/LGMaterialYouPalette.h"
#import "../Theme/LGLiquidGlassView.h"
#import "../UI/LGBubbleStatusBadgeView.h"
#import "../UI/LGEditHistorySheet.h"
#import "../UI/LGSettingsViewController.h"

static const void *kLGGlassOverlayKey     = &kLGGlassOverlayKey;
static const void *kLGBubbleBadgeKey      = &kLGBubbleBadgeKey;
static const void *kLGBubbleTextCacheKey  = &kLGBubbleTextCacheKey;
static const void *kLGGestureInstalledKey = &kLGGestureInstalledKey;

static NSHashTable *gMountedBubbleNodes = nil;
static NSHashTable *gMountedBgNodes = nil;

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

static void lg_installMTProtoHooks(void) {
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
        Protocol *mtProto = objc_getProtocol("MTSerialization");
        Class internalParser = objc_getClass("MTInternalMessageParser");
        unsigned int classCount = 0;
        Class *classes = objc_copyClassList(&classCount);
        if (classes) {
            for (unsigned int i = 0; i < classCount; i++) {
                Class c = classes[i];
                if (c == internalParser) continue;
                BOOL match = (mtProto && class_conformsToProtocol(c, mtProto));
                if (!match) {
                    const char *cname = class_getName(c);
                    if (cname && strstr(cname, "Serialization") != NULL &&
                        class_getInstanceMethod(c, parseSel) != NULL &&
                        class_getInstanceMethod(c, NSSelectorFromString(@"currentLayer")) != NULL) {
                        match = YES;
                    }
                }
                if (match) {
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

#pragma mark - 2. Studio Gesture Delegate, Toast Pill & Bubble Tap Router

@interface LGInteractionCoordinator : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
+ (void)handleBadgeTap:(LGBubbleStatusBadgeView *)badge;
- (void)handleOpenStudioGesture:(UIGestureRecognizer *)gr;
- (void)handleToastTap;
- (void)showLaunchToastOnWindow:(UIWindow *)window;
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

- (void)handleOpenStudioGesture:(UIGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateBegan) {
        [LGSettingsViewController presentFromTopMostController];
    }
}

- (void)handleToastTap {
    [LGSettingsViewController presentFromTopMostController];
}

// Restrict 1-finger long-press strictly to the bottom-right Settings TabBar corner!
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if (gestureRecognizer.view && [gestureRecognizer isKindOfClass:[UILongPressGestureRecognizer class]]) {
        UILongPressGestureRecognizer *lp = (UILongPressGestureRecognizer *)gestureRecognizer;
        if (lp.numberOfTouchesRequired == 1) {
            UIView *win = gestureRecognizer.view;
            CGPoint pt = [touch locationInView:win];
            BOOL inBottomBar = (pt.y >= win.bounds.size.height - 96.0);
            BOOL inRightSettingsTab = (pt.x >= win.bounds.size.width * 0.70);
            return (inBottomBar && inRightSettingsTab);
        }
    }
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)__unused gestureRecognizer
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)__unused otherGestureRecognizer {
    return YES;
}

- (void)showLaunchToastOnWindow:(UIWindow *)window {
    if (!window) return;
    static BOOL shownOnce = NO;
    if (shownOnce) return;
    shownOnce = YES;

    LGLiquidGlassView *toast = [[LGLiquidGlassView alloc] initWithRole:LGSurfaceRoleHybridPill cornerRadius:22.0];
    toast.translatesAutoresizingMaskIntoConstraints = NO;
    toast.alpha = 0.0;
    toast.transform = CGAffineTransformMakeTranslation(0, -30);

    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = @"✨ LiquidGram активен · Зажми «Настройки» внизу";
    lbl.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightBold];
    lbl.textColor = [UIColor labelColor];
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    [toast.contentView addSubview:lbl];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleToastTap)];
    [toast addGestureRecognizer:tap];

    [window addSubview:toast];

    [NSLayoutConstraint activateConstraints:@[
        [toast.topAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.topAnchor constant:8.0],
        [toast.centerXAnchor constraintEqualToAnchor:window.centerXAnchor],
        [toast.heightAnchor constraintEqualToConstant:42.0],
        [toast.widthAnchor constraintLessThanOrEqualToAnchor:window.widthAnchor constant:-24.0],

        [lbl.leadingAnchor constraintEqualToAnchor:toast.contentView.leadingAnchor constant:16.0],
        [lbl.trailingAnchor constraintEqualToAnchor:toast.contentView.trailingAnchor constant:-16.0],
        [lbl.centerYAnchor constraintEqualToAnchor:toast.contentView.centerYAnchor]
    ]];

    [UIView animateWithDuration:0.38 delay:0.15 usingSpringWithDamping:0.78 initialSpringVelocity:0.6 options:0 animations:^{
        toast.alpha = 1.0;
        toast.transform = CGAffineTransformIdentity;
    } completion:^(__unused BOOL finished) {
        [UIView animateWithDuration:0.32 delay:4.2 options:UIViewAnimationOptionCurveEaseIn animations:^{
            toast.alpha = 0.0;
            toast.transform = CGAffineTransformMakeTranslation(0, -24);
        } completion:^(__unused BOOL done) {
            [toast removeFromSuperview];
        }];
    }];
}

@end

#pragma mark - 3. Telegram AsyncDisplayKit & UIKit Liquid Glass x Material You Hooks

static UIView *lg_viewFromNode(id node) {
    SEL viewSel = @selector(view);
    if ([node respondsToSelector:viewSel]) {
        return ((UIView *(*)(id, SEL))objc_msgSend)(node, viewSel);
    }
    return nil;
}

static void lg_styleNavigationBarView(UIView *navView) {
    if (!navView || ![LGConfig shared].customUIEnabled) return;
    LGLiquidGlassView *glass = objc_getAssociatedObject(navView, kLGGlassOverlayKey);
    if (!glass) {
        glass = [[LGLiquidGlassView alloc] initWithRole:LGSurfaceRoleLiquidChrome cornerRadius:0.0];
        glass.userInteractionEnabled = NO;
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(navView, kLGGlassOverlayKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [navView insertSubview:glass atIndex:0];
    }
    glass.frame = navView.bounds;
}

static void lg_styleChatBubbleBackgroundNode(id bgNode, UIView *bgView) {
    if (!bgView) return;
    if (bgNode) {
        @synchronized (gMountedBgNodes) {
            [gMountedBgNodes addObject:bgNode];
        }
    }

    LGLiquidGlassView *glass = objc_getAssociatedObject(bgView, kLGGlassOverlayKey);

    if (![LGConfig shared].customUIEnabled) {
        glass.hidden = YES;
        for (UIView *sub in bgView.subviews) {
            if (sub != glass) sub.alpha = 1.0;
        }
        for (CALayer *sublayer in bgView.layer.sublayers) {
            if (glass == nil || sublayer != glass.layer) sublayer.opacity = 1.0f;
        }
        return;
    }

    LGConfig *cfg = [LGConfig shared];
    LGMaterialYouPalette *palette = [LGMaterialYouPalette currentPaletteForTraitCollection:bgView.traitCollection];

    NSInteger dir = [LGSwiftBridge detectBubbleDirectionFromBackgroundNode:bgNode];
    BOOL isOutgoing = (dir == 1) ||
                      (dir == -1 && bgView.superview && CGRectGetMidX(bgView.frame) > CGRectGetMidX(bgView.superview.bounds));

    // Alternating hybrid design:
    // Incoming = Pure crystal-clear iOS 26 UIGlassEffect(.clear) optical lens refracting the live wallpaper
    // Outgoing = Material You Monet-tinted iOS 26 UIGlassEffect optical lens
    LGSurfaceRole role = isOutgoing ? LGSurfaceRoleMaterialTonal : LGSurfaceRoleLiquidChrome;
    if (!glass) {
        glass = [[LGLiquidGlassView alloc] initWithRole:role cornerRadius:cfg.bubbleCornerRadius interactive:NO];
        glass.userInteractionEnabled = NO;
        objc_setAssociatedObject(bgView, kLGGlassOverlayKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [bgView addSubview:glass];
    }

    // CRITICAL: Hide Telegram's opaque solid bubble bitmap underneath so UIGlassEffect's CABackdropLayer
    // directly lenses and refracts the real animated chat wallpaper behind every bubble!
    for (UIView *sub in bgView.subviews) {
        if (sub != glass) {
            sub.alpha = 0.0;
        }
    }
    for (CALayer *sublayer in bgView.layer.sublayers) {
        if (sublayer != glass.layer) {
            sublayer.opacity = 0.0f;
        }
    }

    glass.hidden = NO;
    glass.role = role;
    glass.cornerRadius = cfg.bubbleCornerRadius;
    glass.customTonalFill = isOutgoing ? palette.primary : nil;
    glass.frame = CGRectInset(bgView.bounds, 1.0, 0.5);
    [glass refreshAppearance];
}

static void lg_decorateBubbleItemNode(id bubbleNode, UIView *bubbleView) {
    if (!bubbleNode || !bubbleView) return;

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

    badge.messageId = msgId;
    badge.peerKey = peerKey;
    objc_setAssociatedObject(badge, kLGBubbleTextCacheKey, info.text, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [badge configureWithDeleted:isDel editCount:edits];
    CGSize sz = [badge intrinsicBadgeSize];
    badge.frame = CGRectMake(fmax(12.0, bubbleView.bounds.size.width - sz.width - 14.0),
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
            if (img) {
                UIColor *seed = [LGMaterialYouPalette extractDominantSeedFromImage:img];
                if (seed) {
                    [[LGConfig shared] updateDynamicWallpaperSeed:seed];
                }
                break;
            }
        }
    }
}

static void (*orig_ASDisplayNodeLayout)(id, SEL) = NULL;

static void hook_ASDisplayNodeLayout(id self, SEL _cmd) {
    if (orig_ASDisplayNodeLayout) {
        orig_ASDisplayNodeLayout(self, _cmd);
    }

    const char *clsName = object_getClassName(self);
    if (!clsName) return;

    if (strstr(clsName, "ChatMessageBackground") != NULL) {
        lg_styleChatBubbleBackgroundNode(self, lg_viewFromNode(self));
    } else if (strstr(clsName, "ChatMessageBubbleItemNode") != NULL) {
        lg_decorateBubbleItemNode(self, lg_viewFromNode(self));
    } else if (strstr(clsName, "NavigationBar") != NULL &&
               strstr(clsName, "Button") == NULL &&
               strstr(clsName, "Title") == NULL) {
        lg_styleNavigationBarView(lg_viewFromNode(self));
    } else if (strstr(clsName, "WallpaperBackgroundNode") != NULL) {
        lg_tryExtractWallpaperSeed(lg_viewFromNode(self));
    }
}

#pragma mark - 4. Universal Window Gestures (Settings Tab Long-Press + 2-Finger Long-Press)

static void lg_attachGesturesToWindow(UIWindow *window) {
    if (!window || objc_getAssociatedObject(window, kLGGestureInstalledKey)) return;
    objc_setAssociatedObject(window, kLGGestureInstalledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    // Gesture 1: Hold bottom-right Settings tab icon for 0.50s
    UILongPressGestureRecognizer *settingsHold = [[UILongPressGestureRecognizer alloc]
                                                  initWithTarget:[LGInteractionCoordinator shared]
                                                          action:@selector(handleOpenStudioGesture:)];
    settingsHold.minimumPressDuration = 0.50;
    settingsHold.numberOfTouchesRequired = 1;
    settingsHold.cancelsTouchesInView = NO;
    settingsHold.delegate = [LGInteractionCoordinator shared];
    [window addGestureRecognizer:settingsHold];

    // Gesture 2: 2-finger long-press (0.50s) anywhere — zero conflict with iOS 3-finger system Undo bar!
    UILongPressGestureRecognizer *twoFingerHold = [[UILongPressGestureRecognizer alloc]
                                                   initWithTarget:[LGInteractionCoordinator shared]
                                                           action:@selector(handleOpenStudioGesture:)];
    twoFingerHold.minimumPressDuration = 0.50;
    twoFingerHold.numberOfTouchesRequired = 2;
    twoFingerHold.cancelsTouchesInView = NO;
    [window addGestureRecognizer:twoFingerHold];
}

static void (*orig_UIWindowMakeKeyAndVisible)(UIWindow *, SEL) = NULL;

static void hook_UIWindowMakeKeyAndVisible(UIWindow *self, SEL _cmd) {
    if (orig_UIWindowMakeKeyAndVisible) {
        orig_UIWindowMakeKeyAndVisible(self, _cmd);
    }
    lg_attachGesturesToWindow(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[LGInteractionCoordinator shared] showLaunchToastOnWindow:self];
    });
}

#pragma mark - Tweak Constructor

__attribute__((constructor))
static void LiquidGramInitialize(void) {
    @autoreleasepool {
        gMountedBubbleNodes = [NSHashTable weakObjectsHashTable];
        gMountedBgNodes = [NSHashTable weakObjectsHashTable];
        (void)[LGConfig shared];
        (void)[LGMessageVault shared];

        lg_installMTProtoHooks();

        Class asNodeCls = objc_getClass("ASDisplayNode");
        if (asNodeCls) {
            orig_ASDisplayNodeLayout = (void (*)(id, SEL))lg_swizzleInstanceMethod(
                asNodeCls, NSSelectorFromString(@"layout"), (IMP)hook_ASDisplayNodeLayout
            );
        }

        orig_UIWindowMakeKeyAndVisible = (void (*)(UIWindow *, SEL))lg_swizzleInstanceMethod(
            [UIWindow class], @selector(makeKeyAndVisible), (IMP)hook_UIWindowMakeKeyAndVisible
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
            lg_installMTProtoHooks();
            if (!orig_ASDisplayNodeLayout) {
                Class lazyNode = objc_getClass("ASDisplayNode");
                if (lazyNode) {
                    orig_ASDisplayNodeLayout = (void (*)(id, SEL))lg_swizzleInstanceMethod(
                        lazyNode, NSSelectorFromString(@"layout"), (IMP)hook_ASDisplayNodeLayout
                    );
                }
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
                    if ([scene isKindOfClass:[UIWindowScene class]]) {
                        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                            lg_attachGesturesToWindow(w);
                            if (w.isKeyWindow) {
                                [[LGInteractionCoordinator shared] showLaunchToastOnWindow:w];
                            }
                        }
                    }
                }
            });
        }];
    }
}
