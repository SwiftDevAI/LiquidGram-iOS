#import "LGEditHistorySheet.h"
#import "LGSettingsViewController.h"
#import "LGExpressiveHostingFactory.h"

@implementation LGEditHistorySheet

+ (void)presentForMessageId:(int32_t)messageId
                    peerKey:(NSString *)peerKey
                  channelId:(int64_t)__unused channelId
                currentText:(nullable NSString *)currentText
                     fromVC:(nullable UIViewController *)presenter {
    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [gen impactOccurred];

    __block __weak UIViewController *weakSheet = nil;
    UIViewController *sheetVC = [LGExpressiveHostingFactory
        makeEditHistoryControllerForMessageId:messageId
                                      peerKey:(peerKey ?: @"global")
                                  currentText:currentText
                                    onDismiss:^{
        UIViewController *strongSheet = weakSheet;
        if (strongSheet) {
            [strongSheet dismissViewControllerAnimated:YES completion:^{
                [LGSettingsViewController cleanupOverlayWindowIfIdle];
            }];
        } else {
            [LGSettingsViewController cleanupOverlayWindowIfIdle];
        }
    }];
    weakSheet = sheetVC;

    sheetVC.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *spc = sheetVC.sheetPresentationController;
        if (spc) {
            spc.detents = @[
                [UISheetPresentationControllerDetent mediumDetent],
                [UISheetPresentationControllerDetent largeDetent]
            ];
            spc.prefersGrabberVisible = YES;
            spc.preferredCornerRadius = 30.0;
        }
    }

    if (presenter) {
        [presenter presentViewController:sheetVC animated:YES completion:nil];
    } else {
        [LGSettingsViewController presentModalOverlayController:sheetVC];
    }
}

@end
