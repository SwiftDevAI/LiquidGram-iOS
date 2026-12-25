#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LGExpressiveHostingFactory : NSObject

+ (UIViewController *)makeStudioControllerWithOnDismiss:(void (^)(void))onDismiss
                                      onOpenDemoHistory:(void (^)(UIViewController *presenter))onOpenDemoHistory;

+ (UIViewController *)makeEditHistoryControllerForMessageId:(int32_t)messageId
                                                    peerKey:(NSString *)peerKey
                                                currentText:(nullable NSString *)currentText
                                                  onDismiss:(void (^)(void))onDismiss;

+ (UIView *)makeLaunchSnackbarViewWithOnOpenStudio:(void (^)(void))onOpenStudio
                                         onDismiss:(void (^)(void))onDismiss;

@end

NS_ASSUME_NONNULL_END
