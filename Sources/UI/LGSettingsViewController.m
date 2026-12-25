#import "LGSettingsViewController.h"
#import "LGEditHistorySheet.h"
#import "LGExpressiveHostingFactory.h"
#import "../Core/LGConfig.h"
#import "../Core/LGMessageVault.h"

static UIWindow *gLGOverlayModalWindow = nil;

@interface LGOverlayHostViewController : UIViewController <UIAdaptivePresentationControllerDelegate>
@end

@implementation LGOverlayHostViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)__unused presentationController {
    [LGSettingsViewController cleanupOverlayWindowIfIdle];
}
@end

@implementation LGSettingsViewController

+ (nullable UIWindowScene *)activeForegroundWindowScene {
    UIWindowScene *fallbackScene = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            if (ws.activationState == UISceneActivationStateForegroundActive) {
                return ws;
            }
            if (!fallbackScene) {
                fallbackScene = ws;
            }
        }
    }
    return fallbackScene;
}

+ (BOOL)isOverlayWindowActive {
    return (gLGOverlayModalWindow != nil && !gLGOverlayModalWindow.isHidden);
}

+ (void)cleanupOverlayWindowIfIdle {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gLGOverlayModalWindow && gLGOverlayModalWindow.rootViewController.presentedViewController == nil) {
            gLGOverlayModalWindow.hidden = YES;
            gLGOverlayModalWindow.rootViewController = nil;
            gLGOverlayModalWindow.windowScene = nil;
            gLGOverlayModalWindow = nil;
        }
    });
}

+ (void)presentModalOverlayController:(UIViewController *)controllerToPresent {
    if (!controllerToPresent) return;

    if (!gLGOverlayModalWindow) {
        UIWindowScene *scene = [self activeForegroundWindowScene];
        if (scene) {
            gLGOverlayModalWindow = [[UIWindow alloc] initWithWindowScene:scene];
            gLGOverlayModalWindow.frame = scene.coordinateSpace.bounds;
        } else {
            gLGOverlayModalWindow = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        }
        gLGOverlayModalWindow.backgroundColor = [UIColor clearColor];
        gLGOverlayModalWindow.windowLevel = UIWindowLevelNormal + 25.0;
        gLGOverlayModalWindow.rootViewController = [[LGOverlayHostViewController alloc] init];
        [gLGOverlayModalWindow makeKeyAndVisible];
    }

    UIViewController *top = gLGOverlayModalWindow.rootViewController;
    while (top.presentedViewController) {
        top = top.presentedViewController;
    }
    if (!top) return;

    if (controllerToPresent.presentationController &&
        [gLGOverlayModalWindow.rootViewController isKindOfClass:[LGOverlayHostViewController class]]) {
        controllerToPresent.presentationController.delegate =
            (LGOverlayHostViewController *)gLGOverlayModalWindow.rootViewController;
    }

    [top presentViewController:controllerToPresent animated:YES completion:nil];
}

+ (void)seedAndPresentDemoEditHistoryFrom:(UIViewController *)presenter {
    int32_t demoId = 777001;
    NSString *demoPeer = @"demo_studio";
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];

    [[LGMessageVault shared] recordSnapshotForMessage:demoId
                                              peerKey:demoPeer
                                                 text:@"Встречаемся сегодня в 18:00 у старого входа, пароль от сейфа 4912."
                                         mediaSummary:nil
                                            timestamp:now - 3600];
    [[LGMessageVault shared] recordSnapshotForMessage:demoId
                                              peerKey:demoPeer
                                                 text:@"Встречаемся сегодня в 19:30 у главного входа, код скажу лично."
                                         mediaSummary:nil
                                            timestamp:now - 1200];
    [[LGMessageVault shared] recordSnapshotForMessage:demoId
                                              peerKey:demoPeer
                                                 text:@"Встречаемся завтра в 19:30 у главного входа!"
                                         mediaSummary:nil
                                            timestamp:now - 120];
    [[LGMessageVault shared] markMessageDeleted:demoId channelId:0];

    [LGEditHistorySheet presentForMessageId:demoId
                                    peerKey:demoPeer
                                  channelId:0
                                currentText:@"Встречаемся завтра в 19:30 у главного входа!"
                                     fromVC:presenter];
}

+ (void)presentFromTopMostController {
    if (gLGOverlayModalWindow && gLGOverlayModalWindow.rootViewController.presentedViewController) {
        return;
    }

    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
    [gen impactOccurred];

    __block __weak UIViewController *weakStudio = nil;
    UIViewController *studioVC = [LGExpressiveHostingFactory
        makeStudioControllerWithOnDismiss:^{
            UIViewController *strongStudio = weakStudio;
            if (strongStudio) {
                [strongStudio dismissViewControllerAnimated:YES completion:^{
                    [LGSettingsViewController cleanupOverlayWindowIfIdle];
                }];
            } else {
                [LGSettingsViewController cleanupOverlayWindowIfIdle];
            }
        }
        onOpenDemoHistory:^(UIViewController *presenter) {
            [LGSettingsViewController seedAndPresentDemoEditHistoryFrom:presenter];
        }
    ];
    weakStudio = studioVC;

    studioVC.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *spc = studioVC.sheetPresentationController;
        if (spc) {
            spc.detents = @[[UISheetPresentationControllerDetent largeDetent]];
            spc.prefersGrabberVisible = YES;
            spc.preferredCornerRadius = 32.0;
        }
    }
    [self presentModalOverlayController:studioVC];
}

@end
