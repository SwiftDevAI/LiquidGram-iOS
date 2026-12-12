#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LGBubbleExtractedInfo : NSObject
@property (nonatomic, assign) int32_t messageId;
@property (nonatomic, copy) NSString *peerKey;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, assign) int32_t timestamp;
@property (nonatomic, assign) BOOL isEditedInTelegram;
@end

@interface LGSwiftBridge : NSObject

/**
 * Uses Swift Mirror reflection to inspect Telegram-iOS's ChatMessageItemView /
 * ChatMessageBubbleItemNode -> item -> content -> Postbox.Message, extracting
 * the exact MTProto Int32 messageId, peerKey, and raw message text without
 * fragile hardcoded ivar byte offsets.
 */
+ (nullable LGBubbleExtractedInfo *)extractMessageInfoFromNode:(id)node;

/**
 * Inspects ChatMessageBackground.type via Swift Mirror:
 * returns 1 for outgoing, 0 for incoming, -1 if unknown.
 */
+ (NSInteger)detectBubbleDirectionFromBackgroundNode:(id)bgNode;

@end

NS_ASSUME_NONNULL_END
