#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LGMTProtoInterceptor : NSObject

/**
 * Intercepts unpacked MTProto TL payloads (both real-time socket updates and
 * updates.getDifference / updates.getChannelDifference RPC responses).
 * When Anti-Delete is enabled, logs deleted IDs to LGMessageVault and returns
 * a PTS-preserving neutralized NSData payload.
 */
+ (NSData *)interceptIncomingTLPayload:(NSData *)data;

/**
 * Inspects a parsed TelegramCore.BoxedMessage when an edit update is detected,
 * persisting the new revision in LGMessageVault even if the chat is off-screen.
 */
+ (void)inspectParsedBoxedMessageIfEdited:(id)boxedMessage rawData:(NSData *)rawData;

@end

NS_ASSUME_NONNULL_END
