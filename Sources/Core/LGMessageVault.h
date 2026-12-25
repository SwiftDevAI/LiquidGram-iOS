#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LGMessageRevision : NSObject
@property (nonatomic, copy) NSString *peerKey;
@property (nonatomic, assign) int32_t messageId;
@property (nonatomic, assign) NSInteger revisionIndex;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy, nullable) NSString *mediaSummary;
@property (nonatomic, assign) NSTimeInterval capturedAt;
@end

@interface LGVaultStats : NSObject
@property (nonatomic, assign) NSUInteger savedDeletedCount;
@property (nonatomic, assign) NSUInteger trackedEditedMessagesCount;
@property (nonatomic, assign) NSUInteger totalRevisionsCount;
@property (nonatomic, assign) uint64_t databaseBytes;
@end

@interface LGMessageVault : NSObject

+ (instancetype)shared NS_SWIFT_NAME(sharedInstance());

// Anti-Delete tracking (channelId == 0 for common-box private/group chats)
- (void)markMessageDeleted:(int32_t)messageId channelId:(int64_t)channelId;
- (void)markMessagesDeleted:(const int32_t *)messageIds count:(NSUInteger)count channelId:(int64_t)channelId;
- (BOOL)isMessageDeleted:(int32_t)messageId channelId:(int64_t)channelId;
- (BOOL)isMessageDeletedAnyScope:(int32_t)messageId NS_SWIFT_NAME(isDeletedAnyScope(messageId:));
- (nullable NSDate *)deletedDateForMessage:(int32_t)messageId channelId:(int64_t)channelId;

// Edit History tracking
- (NSUInteger)recordSnapshotForMessage:(int32_t)messageId
                               peerKey:(NSString *)peerKey
                                  text:(NSString *)text
                          mediaSummary:(nullable NSString *)mediaSummary
                             timestamp:(NSTimeInterval)timestamp NS_SWIFT_NAME(recordSnapshot(messageId:peerKey:text:mediaSummary:timestamp:));

- (NSUInteger)editCountForMessage:(int32_t)messageId peerKey:(NSString *)peerKey NS_SWIFT_NAME(editCount(messageId:peerKey:));
- (NSArray<LGMessageRevision *> *)revisionsForMessage:(int32_t)messageId peerKey:(NSString *)peerKey NS_SWIFT_NAME(revisions(messageId:peerKey:));

// Maintenance & diagnostics
- (LGVaultStats *)fetchStats NS_SWIFT_NAME(fetchStats());
- (void)clearAllHistory NS_SWIFT_NAME(clearAllHistory());

@end

NS_ASSUME_NONNULL_END
