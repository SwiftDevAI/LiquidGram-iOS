#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>

#import "../Core/LGConfig.h"
#import "../Core/LGMessageVault.h"
#import "../Core/LGMTProtoInterceptor.h"
#import "../Theme/LGMaterialYouPalette.h"
#import "../Theme/LGLiquidGlassView.h"
#import "../UI/LGBubbleStatusBadgeView.h"
#import "../UI/LGEditHistorySheet.h"
#import "../UI/LGSettingsViewController.h"

static const void *kLGGlassOverlayKey = &kLGGlassOverlayKey;
static const void *kLGBubbleBadgeKey  = &kLGBubbleBadgeKey;
static const void *kLGGestureInstalledKey = &kLGGestureInstalledKey;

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
    Class internalParser = objc_getClass("MTInternalMessageParser");
    if (internalParser) {
        orig_MTUnwrapMessage = (NSData *(*)(id, SEL, NSData *))lg_swizzleClassMethod(
            internalParser,
            NSSelectorFromString(@"unwrapMessage:"),
            (IMP)hook_MTUnwrapMessage
        );
    }

    // Locate TelegramCore.Serialization (conforms to MTSerialization or ends with ".Serialization")
    SEL parseSel = NSSelectorFromString(@"parseMessage:");
    Protocol *mtProto = objc_getProtocol("MTSerialization");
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

#pragma mark - 2. Telegram AsyncDisplayKit & UIKit Liquid Glass x Material You Hooks

static UIView *lg_viewFromNode(id node) {
    SEL viewSel = @selector(view);
    if ([node respondsToSelector:viewSel]) {
        return ((UIView *(*)(id, SEL))objc_msgSend)(node, viewSel);
    }
    return nil;
}

static NSString *lg_extractVisibleTextFromViewTree(UIView *root, int depth) {
    if (!root || depth > 5) return nil;
    NSMutableArray<NSString *> *chunks = [NSMutableArray array];

    if ([root isKindOfClass:[UILabel class]]) {
        NSString *t = ((UILabel *)root).text;
        if (t.length > 0) [chunks addObject:t];
    } else if ([root isKindOfClass:[UITextView class]]) {
        NSString *t = ((UITextView *)root).text;
        if (t.length > 0) [chunks addObject:t];
    } else {
        SEL attrSel = NSSelectorFromString(@"attributedText");
        if ([root respondsToSelector:attrSel]) {
            id val = ((id (*)(id, SEL))objc_msgSend)(root, attrSel);
            if ([val isKindOfClass:[NSAttributedString class]] && ((NSAttributedString *)val).length > 0) {
                [chunks addObject:[(NSAttributedString *)val string]];
            }
        }
    }

    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:[LGBubbleStatusBadgeView class]]) continue;
        NSString *child = lg_extractVisibleTextFromViewTree(sub, depth + 1);
        if (child.length > 0) [chunks addObject:child];
    }
    return chunks.count > 0 ? [chunks componentsJoinedByString:@"\n"] : nil;
}

static int32_t lg_stableBubbleMessageId(id bubbleNode, UIView *view, NSString **outPeerKey) {
    if (outPeerKey) *outPeerKey = @"tg_chat";

    // Attempt reading accessibilityIdentifier or deterministic pointer/hash fallback if Swift struct ivar is opaque
    if (view.accessibilityIdentifier.length > 0) {
        int val = [view.accessibilityIdentifier intValue];
        if (val > 0) return (int32_t)val;
    }

    // Inspect node description for MessageId(peerId: ..., id: NNN) if present
    NSString *desc = [bubbleNode description];
    if (desc.length > 0) {
        NSRange idRange = [desc rangeOfString:@"id: "];
        if (idRange.location != NSNotFound) {
            NSString *tail = [desc substringFromIndex:NSMaxRange(idRange)];
            int parsed = [tail intValue];
            if (parsed > 0) return (int32_t)parsed;
        }
    }
    return 0;
}

@interface LGBubbleTapRouter : NSObject
+ (void)handleBadgeTap:(LGBubbleStatusBadgeView *)badge;
+ (void)handleOpenStudioGesture:(UIGestureRecognizer *)gr;
@end

@implementation LGBubbleTapRouter

+ (void)handleBadgeTap:(LGBubbleStatusBadgeView *)badge {
    NSString *currentText = lg_extractVisibleTextFromViewTree(badge.superview, 0);
    [LGEditHistorySheet presentForMessageId:badge.messageId
                                    peerKey:badge.peerKey
                                  channelId:badge.channelId
                                currentText:currentText
                                     fromVC:nil];
}

+ (void)handleOpenStudioGesture:(UIGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateBegan || gr.state == UIGestureRecognizerStateEnded) {
        if ([gr isKindOfClass:[UILongPressGestureRecognizer class]] && gr.state != UIGestureRecognizerStateBegan) {
            return;
        }
        [LGSettingsViewController presentFromTopMostController];
    }
}

@end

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
    if (![LGConfig shared].customUIEnabled) {
        LGLiquidGlassView *existing = objc_getAssociatedObject(bgView, kLGGlassOverlayKey);
        existing.hidden = YES;
        return;
    }

    LGConfig *cfg = [LGConfig shared];
    LGMaterialYouPalette *palette = [LGMaterialYouPalette currentPaletteForTraitCollection:bgView.traitCollection];

    // Detect outgoing vs incoming via imageView tint or frame alignment in parent bubble
    BOOL isOutgoing = (bgView.superview && CGRectGetMidX(bgView.frame) > CGRectGetMidX(bgView.superview.bounds));

    // Alternating hybrid design: Outgoing bubbles = Material You Expressive Tonal; Incoming = Liquid Glass Frosted Chrome
    LGSurfaceRole role = isOutgoing ? LGSurfaceRoleMaterialTonal : LGSurfaceRoleLiquidChrome;
    LGLiquidGlassView *glass = objc_getAssociatedObject(bgView, kLGGlassOverlayKey);
    if (!glass) {
        glass = [[LGLiquidGlassView alloc] initWithRole:role cornerRadius:cfg.bubbleCornerRadius];
        glass.userInteractionEnabled = NO;
        objc_setAssociatedObject(bgView, kLGGlassOverlayKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [bgView addSubview:glass];
    }
    glass.hidden = NO;
    glass.role = role;
    glass.cornerRadius = cfg.bubbleCornerRadius;
    glass.customTonalFill = isOutgoing ? palette.outgoingBubbleFill : palette.incomingBubbleFill;
    glass.frame = CGRectInset(bgView.bounds, 1.0, 1.0);
    (void)bgNode;
}

static void lg_decorateBubbleItemNode(id bubbleNode, UIView *bubbleView) {
    if (!bubbleView) return;

    NSString *peerKey = @"tg_chat";
    int32_t msgId = lg_stableBubbleMessageId(bubbleNode, bubbleView, &peerKey);
    if (msgId <= 0) return;

    NSString *visibleText = lg_extractVisibleTextFromViewTree(bubbleView, 0);
    if (visibleText.length > 0 && [LGConfig shared].editHistoryEnabled) {
        [[LGMessageVault shared] recordSnapshotForMessage:msgId
                                                  peerKey:peerKey
                                                     text:visibleText
                                             mediaSummary:nil
                                                timestamp:[[NSDate date] timeIntervalSince1970]];
    }

    BOOL isDel = [[LGMessageVault shared] isMessageDeletedAnyScope:msgId];
    NSUInteger edits = [[LGMessageVault shared] editCountForMessage:msgId peerKey:peerKey];

    LGBubbleStatusBadgeView *badge = objc_getAssociatedObject(bubbleView, kLGBubbleBadgeKey);
    if (!isDel && edits == 0) {
        badge.hidden = YES;
        return;
    }

    if (!badge) {
        badge = [[LGBubbleStatusBadgeView alloc] initWithFrame:CGRectZero];
        [badge addTarget:[LGBubbleTapRouter class]
                  action:@selector(handleBadgeTap:)
        forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(bubbleView, kLGBubbleBadgeKey, badge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [bubbleView addSubview:badge];
    }

    badge.messageId = msgId;
    badge.peerKey = peerKey;
    [badge configureWithDeleted:isDel editCount:edits];
    CGSize sz = [badge intrinsicBadgeSize];
    badge.frame = CGRectMake(fmax(12.0, bubbleView.bounds.size.width - sz.width - 16.0),
                             fmax(4.0, bubbleView.bounds.size.height - sz.height - 4.0),
                             sz.width,
                             sz.height);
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
    } else if (strstr(clsName, "NavigationBar") != NULL && strstr(clsName, "Button") == NULL) {
        lg_styleNavigationBarView(lg_viewFromNode(self));
    } else if (strstr(clsName, "WallpaperBackgroundNode") != NULL) {
        lg_tryExtractWallpaperSeed(lg_viewFromNode(self));
    } else if (strstr(clsName, "TabBar") != NULL && strstr(clsName, "Node") != NULL) {
        UIView *tabView = lg_viewFromNode(self);
        if (tabView && !objc_getAssociatedObject(tabView, kLGGestureInstalledKey)) {
            objc_setAssociatedObject(tabView, kLGGestureInstalledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc]
                                                initWithTarget:[LGBubbleTapRouter class]
                                                        action:@selector(handleOpenStudioGesture:)];
            lp.minimumPressDuration = 0.55;
            [tabView addGestureRecognizer:lp];

            if ([LGConfig shared].customUIEnabled) {
                LGLiquidGlassView *dockGlass = [[LGLiquidGlassView alloc] initWithRole:LGSurfaceRoleLiquidChrome cornerRadius:26.0];
                dockGlass.userInteractionEnabled = NO;
                dockGlass.frame = CGRectInset(tabView.bounds, 10.0, 4.0);
                dockGlass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                [tabView insertSubview:dockGlass atIndex:0];
            }
        }
    }
}

#pragma mark - 3. Universal UIWindow 3-Finger Studio Gesture & UITabBar Fallback

static void (*orig_UIWindowMakeKeyAndVisible)(UIWindow *, SEL) = NULL;

static void hook_UIWindowMakeKeyAndVisible(UIWindow *self, SEL _cmd) {
    if (orig_UIWindowMakeKeyAndVisible) {
        orig_UIWindowMakeKeyAndVisible(self, _cmd);
    }
    if (!objc_getAssociatedObject(self, kLGGestureInstalledKey)) {
        objc_setAssociatedObject(self, kLGGestureInstalledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UITapGestureRecognizer *threeFingerTap = [[UITapGestureRecognizer alloc]
                                                  initWithTarget:[LGBubbleTapRouter class]
                                                          action:@selector(handleOpenStudioGesture:)];
        threeFingerTap.numberOfTouchesRequired = 3;
        threeFingerTap.numberOfTapsRequired = 2;
        threeFingerTap.cancelsTouchesInView = NO;
        [self addGestureRecognizer:threeFingerTap];
    }
}

#pragma mark - Tweak Constructor

__attribute__((constructor))
static void LiquidGramInitialize(void) {
    @autoreleasepool {
        // Initialize configuration & SQLite WAL Vault early
        (void)[LGConfig shared];
        (void)[LGMessageVault shared];

        // Install MTProto Anti-Delete & Anti-Edit hooks immediately if loaded,
        // and re-scan after UIApplicationDidFinishLaunching in case frameworks dlopen lazily.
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

        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(__unused NSNotification *note) {
            if (!orig_MTUnwrapMessage || !orig_MTSerializationParse) {
                lg_installMTProtoHooks();
            }
            if (!orig_ASDisplayNodeLayout) {
                Class lazyNode = objc_getClass("ASDisplayNode");
                if (lazyNode) {
                    orig_ASDisplayNodeLayout = (void (*)(id, SEL))lg_swizzleInstanceMethod(
                        lazyNode, NSSelectorFromString(@"layout"), (IMP)hook_ASDisplayNodeLayout
                    );
                }
            }
        }];
    }
}
