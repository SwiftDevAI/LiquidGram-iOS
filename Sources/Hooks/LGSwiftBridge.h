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
+ (NSInteger)detectBubbleDirectionFromBackgroundNode:(nullable id)bgNode;

/**
 * Inspects ChatMessageBackground.type (incoming/outgoing + Top/Bottom/Both merge type):
 * returns -1 if unknown, else bitmask:
 *   bit 0 (1) = isOutgoing
 *   bit  1 (2) = mergedTop (adjacent grouped bubble above)
 *   bit 2 (4) = mergedBottom (adjacent grouped bubble below)
 */
+ (NSInteger)extractBubbleMaskFromBackgroundNode:(nullable id)bgNode;

@end

NS_ASSUME_NONNULL_END
