#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LGBubbleStatusBadgeView : UIControl

@property (nonatomic, assign) int32_t messageId;
@property (nonatomic, copy) NSString *peerKey;
@property (nonatomic, assign) int64_t channelId;
@property (nonatomic, assign) BOOL isDeleted;
@property (nonatomic, assign) NSUInteger editCount;

- (void)configureWithDeleted:(BOOL)isDeleted editCount:(NSUInteger)editCount;
- (CGSize)intrinsicBadgeSize;

@end

NS_ASSUME_NONNULL_END
