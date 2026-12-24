#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LGSettingsViewController : UIViewController

+ (void)presentFromTopMostController;
+ (void)presentModalOverlayController:(UIViewController *)controllerToPresent;
+ (void)cleanupOverlayWindowIfIdle;
+ (BOOL)isOverlayWindowActive;

@end

NS_ASSUME_NONNULL_END
