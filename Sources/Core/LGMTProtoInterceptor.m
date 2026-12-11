#import "LGMTProtoInterceptor.h"
#import "LGConfig.h"
#import "LGMessageVault.h"
#import "LGTLCore.h"
#include <stdlib.h>

static void lg_on_deleted_callback(int64_t channel_id,
                                   const int32_t *msg_ids,
                                   size_t count,
                                   void * __unused user_ctx) {
    if (count == 0 || !msg_ids) return;
    [[LGMessageVault shared] markMessagesDeleted:msg_ids count:(NSUInteger)count channelId:channel_id];
}

@implementation LGMTProtoInterceptor

+ (NSData *)interceptIncomingTLPayload:(NSData *)data {
    if (!data || data.length < 20 || ![LGConfig shared].antiDeleteEnabled) {
        return data;
    }

    LGTLRewriteResult res = lg_tl_neutralize_deletes((const uint8_t *)data.bytes,
                                                     data.length,
                                                     lg_on_deleted_callback,
                                                     NULL);
    if (res.modified && res.data != NULL) {
        return [NSData dataWithBytesNoCopy:res.data length:res.length freeWhenDone:YES];
    }
    return data;
}

+ (void)inspectParsedBoxedMessageIfEdited:(id)boxedMessage rawData:(NSData *)rawData {
    if (!boxedMessage || !rawData || ![LGConfig shared].editHistoryEnabled) {
        return;
    }
    if (!lg_tl_contains_edit_update((const uint8_t *)rawData.bytes, rawData.length)) {
        return;
    }

    // TelegramCore.BoxedMessage formats `.message(flags: ..., id: 123, ..., peerId: .peerChannel(channelId: 999), ..., message: "...")`
    NSString *desc = [boxedMessage description];
    if (desc.length == 0 || [desc containsString:@"[[redacted]]"]) {
        return;
    }

    static NSRegularExpression *msgRegex = nil;
    static NSRegularExpression *peerRegex = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        msgRegex = [NSRegularExpression regularExpressionWithPattern:@"\\.message\\([^)]*?\\bid:\\s*(\\d+).*?\\bmessage:\\s*\"((?:[^\"\\\\]|\\\\.)*)\""
                                                             options:NSRegularExpressionDotMatchesLineSeparators
                                                               error:nil];
        peerRegex = [NSRegularExpression regularExpressionWithPattern:@"peerId:\\s*\\.(peerUser|peerChat|peerChannel)\\([^:]+:\\s*(\\d+)\\)"
                                                              options:0
                                                                error:nil];
    });

    NSTextCheckingResult *match = [msgRegex firstMatchInString:desc options:0 range:NSMakeRange(0, desc.length)];
    if (!match || match.numberOfRanges < 3) return;

    int32_t msgId = [[desc substringWithRange:[match rangeAtIndex:1]] intValue];
    NSString *text = [desc substringWithRange:[match rangeAtIndex:2]];
    if (msgId <= 0 || text.length == 0) return;

    NSString *peerKey = @"global";
    NSTextCheckingResult *peerMatch = [peerRegex firstMatchInString:desc options:0 range:NSMakeRange(0, desc.length)];
    if (peerMatch && peerMatch.numberOfRanges >= 3) {
        NSString *peerKind = [desc substringWithRange:[peerMatch rangeAtIndex:1]];
        NSString *peerVal = [desc substringWithRange:[peerMatch rangeAtIndex:2]];
        peerKey = [NSString stringWithFormat:@"%@_%@", peerKind, peerVal];
    }

    [[LGMessageVault shared] recordSnapshotForMessage:msgId
                                              peerKey:peerKey
                                                 text:text
                                         mediaSummary:nil
                                            timestamp:[[NSDate date] timeIntervalSince1970]];
}

@end
