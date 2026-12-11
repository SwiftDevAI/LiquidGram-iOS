#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LGEditHistorySheet : UIViewController

+ (void)presentForMessageId:(int32_t)messageId
                    peerKey:(NSString *)peerKey
                  channelId:(int64_t)channelId
                currentText:(nullable NSString *)currentText
                     fromVC:(nullable UIViewController *)presenter;

@end

NS_ASSUME_NONNULL_END
