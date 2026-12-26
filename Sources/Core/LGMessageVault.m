#import "LGMessageVault.h"
#import "LGConfig.h"
#import <sqlite3.h>

@implementation LGMessageRevision
@end

@implementation LGVaultStats
@end

@interface LGMessageVault () {
    sqlite3 *_db;
    dispatch_queue_t _dbQueue;
}
@property (nonatomic, copy) NSString *dbPath;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *deletedCache;     // "ch:msg" -> timestamp
@property (nonatomic, strong) NSMutableSet<NSNumber *> *deletedAnyMsgIdSet;                  // quick msgId lookup
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *revisionCountMap; // "peer:msg" -> total snapshots
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *latestTextMap;    // "peer:msg" -> latest text
@end

@implementation LGMessageVault

+ (instancetype)shared {
    static LGMessageVault *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[LGMessageVault alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _dbQueue = dispatch_queue_create("com.liquidgram.vault.sqlite", DISPATCH_QUEUE_SERIAL);
        _deletedCache = [NSMutableDictionary dictionary];
        _deletedAnyMsgIdSet = [NSMutableSet set];
        _revisionCountMap = [NSMutableDictionary dictionary];
        _latestTextMap = [NSMutableDictionary dictionary];

        NSArray<NSString *> *paths = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
        NSString *baseDir = [paths.firstObject ?: NSTemporaryDirectory() stringByAppendingPathComponent:@"LiquidGram"];
        [[NSFileManager defaultManager] createDirectoryAtPath:baseDir withIntermediateDirectories:YES attributes:nil error:nil];
        _dbPath = [baseDir stringByAppendingPathComponent:@"LiquidVault.sqlite3"];

        dispatch_sync(_dbQueue, ^{
            [self openDatabaseLocked];
            [self warmCachesLocked];
        });
    }
    return self;
}

- (void)openDatabaseLocked {
    if (sqlite3_open_v2(_dbPath.UTF8String, &_db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, NULL) != SQLITE_OK) {
        return;
    }
    const char *schemaSQL =
        "PRAGMA journal_mode = WAL;"
        "PRAGMA synchronous = NORMAL;"
        "CREATE TABLE IF NOT EXISTS deleted_messages ("
        "  channel_id INTEGER NOT NULL,"
        "  msg_id INTEGER NOT NULL,"
        "  deleted_at REAL NOT NULL,"
        "  PRIMARY KEY (channel_id, msg_id)"
        ");"
        "CREATE INDEX IF NOT EXISTS idx_deleted_msgid ON deleted_messages(msg_id);"
        "CREATE TABLE IF NOT EXISTS message_revisions ("
        "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
        "  peer_key TEXT NOT NULL,"
        "  msg_id INTEGER NOT NULL,"
        "  revision_index INTEGER NOT NULL,"
        "  content_text TEXT NOT NULL,"
        "  media_summary TEXT,"
        "  captured_at REAL NOT NULL"
        ");"
        "CREATE INDEX IF NOT EXISTS idx_rev_lookup ON message_revisions(peer_key, msg_id, revision_index);";
    sqlite3_exec(_db, schemaSQL, NULL, NULL, NULL);
}

- (void)warmCachesLocked {
    if (!_db) return;

    sqlite3_stmt *delStmt = NULL;
    if (sqlite3_prepare_v2(_db, "SELECT channel_id, msg_id, deleted_at FROM deleted_messages;", -1, &delStmt, NULL) == SQLITE_OK) {
        while (sqlite3_step(delStmt) == SQLITE_ROW) {
            int64_t chId = sqlite3_column_int64(delStmt, 0);
            int32_t msgId = sqlite3_column_int(delStmt, 1);
            double ts = sqlite3_column_double(delStmt, 2);
            NSString *key = [NSString stringWithFormat:@"%lld:%d", chId, msgId];
            _deletedCache[key] = @(ts);
            [_deletedAnyMsgIdSet addObject:@(msgId)];
        }
        sqlite3_finalize(delStmt);
    }

    // Load all message revisions in chronological insertion order, prune any consecutive duplicate
    // snapshots caused by earlier cache warm-up bug, and count ONLY distinct consecutive text changes.
    NSMutableArray<NSNumber *> *duplicateRowIds = [NSMutableArray array];
    sqlite3_stmt *revStmt = NULL;
    const char *revSQL =
        "SELECT id, peer_key, msg_id, content_text "
        "FROM message_revisions ORDER BY id ASC;";
    if (sqlite3_prepare_v2(_db, revSQL, -1, &revStmt, NULL) == SQLITE_OK) {
        while (sqlite3_step(revStmt) == SQLITE_ROW) {
            int64_t rowId = sqlite3_column_int64(revStmt, 0);
            const char *pk = (const char *)sqlite3_column_text(revStmt, 1);
            int32_t msgId = sqlite3_column_int(revStmt, 2);
            const char *txt = (const char *)sqlite3_column_text(revStmt, 3);
            if (!pk || !txt) continue;

            NSString *composite = [NSString stringWithFormat:@"%s:%d", pk, msgId];
            NSString *rawText = [NSString stringWithUTF8String:txt] ?: @"";
            NSString *cleanText = [rawText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";

            NSString *prevText = _latestTextMap[composite];
            if (prevText && [prevText isEqualToString:cleanText]) {
                [duplicateRowIds addObject:@(rowId)];
                continue;
            }

            NSUInteger prevCount = [_revisionCountMap[composite] unsignedIntegerValue];
            _latestTextMap[composite] = cleanText;
            _revisionCountMap[composite] = @(prevCount + 1);
        }
        sqlite3_finalize(revStmt);
    }

    if (duplicateRowIds.count > 0) {
        sqlite3_exec(_db, "BEGIN TRANSACTION;", NULL, NULL, NULL);
        sqlite3_stmt *pruneStmt = NULL;
        if (sqlite3_prepare_v2(_db, "DELETE FROM message_revisions WHERE id = ?;", -1, &pruneStmt, NULL) == SQLITE_OK) {
            for (NSNumber *rid in duplicateRowIds) {
                sqlite3_bind_int64(pruneStmt, 1, rid.longLongValue);
                sqlite3_step(pruneStmt);
                sqlite3_reset(pruneStmt);
            }
            sqlite3_finalize(pruneStmt);
        }
        sqlite3_exec(_db, "COMMIT;", NULL, NULL, NULL);
    }
}

#pragma mark - Anti-Delete

- (void)markMessageDeleted:(int32_t)messageId channelId:(int64_t)channelId {
    [self markMessagesDeleted:&messageId count:1 channelId:channelId];
}

- (void)markMessagesDeleted:(const int32_t *)messageIds count:(NSUInteger)count channelId:(int64_t)channelId {
    if (count == 0 || messageIds == NULL) return;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSMutableArray<NSNumber *> *idsCopy = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; i++) {
        if (messageIds[i] > 0) {
            [idsCopy addObject:@(messageIds[i])];
        }
    }
    if (idsCopy.count == 0) return;

    dispatch_async(_dbQueue, ^{
        if (!self->_db) return;
        sqlite3_exec(self->_db, "BEGIN TRANSACTION;", NULL, NULL, NULL);
        sqlite3_stmt *stmt = NULL;
        const char *sql = "INSERT OR IGNORE INTO deleted_messages (channel_id, msg_id, deleted_at) VALUES (?, ?, ?);";
        if (sqlite3_prepare_v2(self->_db, sql, -1, &stmt, NULL) == SQLITE_OK) {
            for (NSNumber *num in idsCopy) {
                int32_t mid = num.intValue;
                sqlite3_bind_int64(stmt, 1, channelId);
                sqlite3_bind_int(stmt, 2, mid);
                sqlite3_bind_double(stmt, 3, now);
                sqlite3_step(stmt);
                sqlite3_reset(stmt);

                NSString *key = [NSString stringWithFormat:@"%lld:%d", channelId, mid];
                @synchronized (self) {
                    if (!self->_deletedCache[key]) {
                        self->_deletedCache[key] = @(now);
                    }
                    [self->_deletedAnyMsgIdSet addObject:@(mid)];
                }
            }
            sqlite3_finalize(stmt);
        }
        sqlite3_exec(self->_db, "COMMIT;", NULL, NULL, NULL);

        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:LGMessageVaultDidUpdateNotification
                                                                object:self
                                                              userInfo:@{@"deletedIds": idsCopy, @"channelId": @(channelId)}];
        });
    });
}

- (BOOL)isMessageDeleted:(int32_t)messageId channelId:(int64_t)channelId {
    NSString *key = [NSString stringWithFormat:@"%lld:%d", channelId, messageId];
    @synchronized (self) {
        return _deletedCache[key] != nil;
    }
}

- (BOOL)isMessageDeletedAnyScope:(int32_t)messageId {
    @synchronized (self) {
        return [_deletedAnyMsgIdSet containsObject:@(messageId)];
    }
}

- (nullable NSDate *)deletedDateForMessage:(int32_t)messageId channelId:(int64_t)channelId {
    NSString *key = [NSString stringWithFormat:@"%lld:%d", channelId, messageId];
    NSNumber *ts = nil;
    @synchronized (self) {
        ts = _deletedCache[key];
        if (!ts && channelId == 0) {
            for (NSString *k in _deletedCache) {
                if ([k hasSuffix:[NSString stringWithFormat:@":%d", messageId]]) {
                    ts = _deletedCache[k];
                    break;
                }
            }
        }
    }
    return ts ? [NSDate dateWithTimeIntervalSince1970:ts.doubleValue] : nil;
}

#pragma mark - Edit History

- (NSUInteger)recordSnapshotForMessage:(int32_t)messageId
                               peerKey:(NSString *)peerKey
                                  text:(NSString *)text
                          mediaSummary:(nullable NSString *)mediaSummary
                             timestamp:(NSTimeInterval)timestamp {
    if (![LGConfig shared].editHistoryEnabled) return 0;
    if (messageId <= 0 || peerKey.length == 0) return 0;
    NSString *cleanText = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    if (cleanText.length == 0 && mediaSummary.length == 0) return 0;

    NSString *composite = [NSString stringWithFormat:@"%@:%d", peerKey, messageId];
    __block NSUInteger resultingEditCount = 0;

    @synchronized (self) {
        NSString *previous = _latestTextMap[composite];
        NSUInteger currentTotal = [_revisionCountMap[composite] unsignedIntegerValue];
        if (previous && [previous isEqualToString:cleanText]) {
            return currentTotal > 1 ? (currentTotal - 1) : 0;
        }
        NSUInteger nextIndex = currentTotal; // 0 = original, 1 = 1st edit, etc.
        _latestTextMap[composite] = cleanText;
        _revisionCountMap[composite] = @(nextIndex + 1);
        resultingEditCount = nextIndex;

        NSTimeInterval ts = timestamp > 0 ? timestamp : [[NSDate date] timeIntervalSince1970];
        NSString *peerCopy = [peerKey copy];
        NSString *mediaCopy = [mediaSummary copy];

        dispatch_async(_dbQueue, ^{
            if (!self->_db) return;
            sqlite3_stmt *stmt = NULL;
            const char *sql =
                "INSERT INTO message_revisions (peer_key, msg_id, revision_index, content_text, media_summary, captured_at) "
                "VALUES (?, ?, ?, ?, ?, ?);";
            if (sqlite3_prepare_v2(self->_db, sql, -1, &stmt, NULL) == SQLITE_OK) {
                sqlite3_bind_text(stmt, 1, peerCopy.UTF8String, -1, SQLITE_TRANSIENT);
                sqlite3_bind_int(stmt, 2, messageId);
                sqlite3_bind_int(stmt, 3, (int)nextIndex);
                sqlite3_bind_text(stmt, 4, cleanText.UTF8String, -1, SQLITE_TRANSIENT);
                if (mediaCopy.length > 0) {
                    sqlite3_bind_text(stmt, 5, mediaCopy.UTF8String, -1, SQLITE_TRANSIENT);
                } else {
                    sqlite3_bind_null(stmt, 5);
                }
                sqlite3_bind_double(stmt, 6, ts);
                sqlite3_step(stmt);
                sqlite3_finalize(stmt);
            }
            if (nextIndex > 0) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:LGMessageVaultDidUpdateNotification
                                                                        object:self
                                                                      userInfo:@{@"editedId": @(messageId), @"peerKey": peerCopy}];
                });
            }
        });
    }
    return resultingEditCount;
}

- (NSUInteger)editCountForMessage:(int32_t)messageId peerKey:(NSString *)peerKey {
    NSString *composite = [NSString stringWithFormat:@"%@:%d", peerKey, messageId];
    @synchronized (self) {
        NSUInteger total = [_revisionCountMap[composite] unsignedIntegerValue];
        return total > 1 ? (total - 1) : 0;
    }
}

- (NSArray<LGMessageRevision *> *)revisionsForMessage:(int32_t)messageId peerKey:(NSString *)peerKey {
    NSMutableArray<LGMessageRevision *> *items = [NSMutableArray array];
    dispatch_sync(_dbQueue, ^{
        if (!self->_db) return;
        sqlite3_stmt *stmt = NULL;
        const char *sql =
            "SELECT revision_index, content_text, media_summary, captured_at "
            "FROM message_revisions WHERE peer_key = ? AND msg_id = ? ORDER BY id ASC;";
        if (sqlite3_prepare_v2(self->_db, sql, -1, &stmt, NULL) == SQLITE_OK) {
            sqlite3_bind_text(stmt, 1, peerKey.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_bind_int(stmt, 2, messageId);
            NSString *lastCleanText = nil;
            int normalizedIndex = 0;
            while (sqlite3_step(stmt) == SQLITE_ROW) {
                const char *txt = (const char *)sqlite3_column_text(stmt, 1);
                NSString *rawText = txt ? [NSString stringWithUTF8String:txt] : @"";
                NSString *cleanText = [rawText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
                if (lastCleanText && [lastCleanText isEqualToString:cleanText]) {
                    continue;
                }
                lastCleanText = cleanText;

                LGMessageRevision *rev = [[LGMessageRevision alloc] init];
                rev.peerKey = peerKey;
                rev.messageId = messageId;
                rev.revisionIndex = normalizedIndex++;
                rev.text = cleanText;
                const char *med = (const char *)sqlite3_column_text(stmt, 2);
                rev.mediaSummary = med ? [NSString stringWithUTF8String:med] : nil;
                rev.capturedAt = sqlite3_column_double(stmt, 3);
                [items addObject:rev];
            }
            sqlite3_finalize(stmt);
        }
    });
    return items;
}

- (LGVaultStats *)fetchStats {
    LGVaultStats *stats = [[LGVaultStats alloc] init];
    dispatch_sync(_dbQueue, ^{
        if (!self->_db) return;
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, "SELECT COUNT(*) FROM deleted_messages;", -1, &stmt, NULL) == SQLITE_OK) {
            if (sqlite3_step(stmt) == SQLITE_ROW) stats.savedDeletedCount = (NSUInteger)sqlite3_column_int64(stmt, 0);
            sqlite3_finalize(stmt);
        }
        if (sqlite3_prepare_v2(self->_db, "SELECT COUNT(*) FROM message_revisions;", -1, &stmt, NULL) == SQLITE_OK) {
            if (sqlite3_step(stmt) == SQLITE_ROW) stats.totalRevisionsCount = (NSUInteger)sqlite3_column_int64(stmt, 0);
            sqlite3_finalize(stmt);
        }
        if (sqlite3_prepare_v2(self->_db, "SELECT COUNT(*) FROM (SELECT 1 FROM message_revisions GROUP BY peer_key, msg_id HAVING COUNT(DISTINCT content_text) > 1);", -1, &stmt, NULL) == SQLITE_OK) {
            if (sqlite3_step(stmt) == SQLITE_ROW) stats.trackedEditedMessagesCount = (NSUInteger)sqlite3_column_int64(stmt, 0);
            sqlite3_finalize(stmt);
        }
    });
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:_dbPath error:nil];
    stats.databaseBytes = [attrs fileSize];
    return stats;
}

- (void)clearAllHistory {
    @synchronized (self) {
        [_deletedCache removeAllObjects];
        [_deletedAnyMsgIdSet removeAllObjects];
        [_revisionCountMap removeAllObjects];
        [_latestTextMap removeAllObjects];
    }
    dispatch_async(_dbQueue, ^{
        if (!self->_db) return;
        sqlite3_exec(self->_db, "DELETE FROM deleted_messages; DELETE FROM message_revisions; VACUUM;", NULL, NULL, NULL);
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:LGMessageVaultDidUpdateNotification object:self];
        });
    });
}

@end
