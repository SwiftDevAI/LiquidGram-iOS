import Foundation
import SQLite3

public struct MessageRevisionRecord: Identifiable, Hashable, Codable {
    public var id: String { "\(chatId)_\(messageId)_\(revisionIndex)" }
    public let chatId: Int64
    public let messageId: Int64
    public let revisionIndex: Int
    public let text: String
    public let mediaSummary: String?
    public let capturedAt: TimeInterval
}

public struct RescuedDeletedMessage: Identifiable, Hashable, Codable {
    public var id: String { "\(chatId)_\(messageId)" }
    public let chatId: Int64
    public let chatTitle: String
    public let messageId: Int64
    public let senderName: String
    public let isOutgoing: Bool
    public let originalDate: Int
    public let deletedAt: TimeInterval
    public let text: String
    public let mediaLabel: String?
    public let photoLocalPath: String?
}

@MainActor
public final class LiquidVaultStore: ObservableObject {
    public static let shared = LiquidVaultStore()

    @Published public private(set) var rescuedCount: Int = 0
    @Published public private(set) var editedMessagesCount: Int = 0
    @Published public private(set) var totalRevisionsCount: Int = 0
    @Published public private(set) var vaultRevisionTick: UInt64 = 0

    private var db: OpaquePointer?
    private let dbURL: URL

    // Fast O(1) in-memory caches for 120Hz SwiftUI scrolling
    private var deletedMap: [String: RescuedDeletedMessage] = [:]
    private var latestTextByKey: [String: String] = [:]
    private var revisionCountByKey: [String: Int] = [:]

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("LiquidGramVault", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.dbURL = dir.appendingPathComponent("vault_v2.sqlite3")

        openDatabase()
        warmCaches()
    }

    private func key(_ chatId: Int64, _ messageId: Int64) -> String {
        "\(chatId):\(messageId)"
    }

    private func openDatabase() {
        if sqlite3_open(dbURL.path, &db) != SQLITE_OK {
            return
        }
        let schema = """
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
        CREATE TABLE IF NOT EXISTS rescued_deleted (
            chat_id INTEGER NOT NULL,
            msg_id INTEGER NOT NULL,
            chat_title TEXT NOT NULL,
            sender_name TEXT NOT NULL,
            is_outgoing INTEGER NOT NULL,
            original_date INTEGER NOT NULL,
            deleted_at REAL NOT NULL,
            content_text TEXT NOT NULL,
            media_label TEXT,
            photo_path TEXT,
            PRIMARY KEY (chat_id, msg_id)
        );
        CREATE TABLE IF NOT EXISTS message_revisions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            chat_id INTEGER NOT NULL,
            msg_id INTEGER NOT NULL,
            rev_index INTEGER NOT NULL,
            content_text TEXT NOT NULL,
            media_summary TEXT,
            captured_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_revisions_lookup ON message_revisions(chat_id, msg_id, rev_index);
        """
        sqlite3_exec(db, schema, nil, nil, nil)
    }

    private func warmCaches() {
        guard let db else { return }
        deletedMap.removeAll()
        latestTextByKey.removeAll()
        revisionCountByKey.removeAll()

        var delStmt: OpaquePointer?
        let delSQL = "SELECT chat_id, msg_id, chat_title, sender_name, is_outgoing, original_date, deleted_at, content_text, media_label, photo_path FROM rescued_deleted;"
        if sqlite3_prepare_v2(db, delSQL, -1, &delStmt, nil) == SQLITE_OK {
            while sqlite3_step(delStmt) == SQLITE_ROW {
                let cid = sqlite3_column_int64(delStmt, 0)
                let mid = sqlite3_column_int64(delStmt, 1)
                let cTitle = sqlite3_column_text(delStmt, 2).map { String(cString: $0) } ?? "Чат"
                let sName = sqlite3_column_text(delStmt, 3).map { String(cString: $0) } ?? "Пользователь"
                let isOut = sqlite3_column_int(delStmt, 4) != 0
                let origDate = Int(sqlite3_column_int64(delStmt, 5))
                let delAt = sqlite3_column_double(delStmt, 6)
                let txt = sqlite3_column_text(delStmt, 7).map { String(cString: $0) } ?? ""
                let med = sqlite3_column_text(delStmt, 8).map { String(cString: $0) }
                let pPath = sqlite3_column_text(delStmt, 9).map { String(cString: $0) }

                let item = RescuedDeletedMessage(
                    chatId: cid,
                    chatTitle: cTitle,
                    messageId: mid,
                    senderName: sName,
                    isOutgoing: isOut,
                    originalDate: origDate,
                    deletedAt: delAt,
                    text: txt,
                    mediaLabel: med,
                    photoLocalPath: pPath
                )
                deletedMap[key(cid, mid)] = item
            }
            sqlite3_finalize(delStmt)
        }

        var revStmt: OpaquePointer?
        let revSQL = "SELECT chat_id, msg_id, rev_index, content_text FROM message_revisions ORDER BY rev_index ASC;"
        if sqlite3_prepare_v2(db, revSQL, -1, &revStmt, nil) == SQLITE_OK {
            var totalRevs = 0
            while sqlite3_step(revStmt) == SQLITE_ROW {
                let cid = sqlite3_column_int64(revStmt, 0)
                let mid = sqlite3_column_int64(revStmt, 1)
                let txt = sqlite3_column_text(revStmt, 3).map { String(cString: $0) } ?? ""
                let k = key(cid, mid)
                latestTextByKey[k] = txt
                revisionCountByKey[k, default: 0] += 1
                totalRevs += 1
            }
            sqlite3_finalize(revStmt)
            self.totalRevisionsCount = totalRevs
        }

        recomputeCounters()
    }

    private func recomputeCounters() {
        rescuedCount = deletedMap.count
        editedMessagesCount = revisionCountByKey.values.filter { $0 > 1 }.count
    }

    // MARK: - Anti-Delete API

    public func saveDeletedMessage(_ record: RescuedDeletedMessage) {
        guard AppSettings.shared.antiDeleteEnabled, let db else { return }
        let k = key(record.chatId, record.messageId)
        if deletedMap[k] != nil { return }
        deletedMap[k] = record

        var stmt: OpaquePointer?
        let sql = """
        INSERT OR REPLACE INTO rescued_deleted
        (chat_id, msg_id, chat_title, sender_name, is_outgoing, original_date, deleted_at, content_text, media_label, photo_path)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            sqlite3_bind_int64(stmt, 1, record.chatId)
            sqlite3_bind_int64(stmt, 2, record.messageId)
            sqlite3_bind_text(stmt, 3, (record.chatTitle as NSString).utf8String, -1, transient)
            sqlite3_bind_text(stmt, 4, (record.senderName as NSString).utf8String, -1, transient)
            sqlite3_bind_int(stmt, 5, record.isOutgoing ? 1 : 0)
            sqlite3_bind_int64(stmt, 6, Int64(record.originalDate))
            sqlite3_bind_double(stmt, 7, record.deletedAt)
            sqlite3_bind_text(stmt, 8, (record.text as NSString).utf8String, -1, transient)
            if let m = record.mediaLabel {
                sqlite3_bind_text(stmt, 9, (m as NSString).utf8String, -1, transient)
            } else {
                sqlite3_bind_null(stmt, 9)
            }
            if let p = record.photoLocalPath {
                sqlite3_bind_text(stmt, 10, (p as NSString).utf8String, -1, transient)
            } else {
                sqlite3_bind_null(stmt, 10)
            }
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
        recomputeCounters()
        vaultRevisionTick &+= 1
    }

    public func isDeleted(chatId: Int64, messageId: Int64) -> Bool {
        deletedMap[key(chatId, messageId)] != nil
    }

    public func deletedRecord(chatId: Int64, messageId: Int64) -> RescuedDeletedMessage? {
        deletedMap[key(chatId, messageId)]
    }

    public func rescuedMessages(forChat chatId: Int64) -> [RescuedDeletedMessage] {
        deletedMap.values
            .filter { $0.chatId == chatId }
            .sorted { $0.originalDate < $1.originalDate }
    }

    public func allRescuedMessages() -> [RescuedDeletedMessage] {
        deletedMap.values.sorted { $0.deletedAt > $1.deletedAt }
    }

    // MARK: - Edit History API

    @discardableResult
    public func recordSnapshot(
        chatId: Int64,
        messageId: Int64,
        text: String,
        mediaSummary: String? = nil,
        timestamp: TimeInterval = Date().timeIntervalSince1970
    ) -> Int {
        guard AppSettings.shared.editHistoryEnabled, let db else { return 0 }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty && (mediaSummary ?? "").isEmpty { return 0 }

        let k = key(chatId, messageId)
        let currentCount = revisionCountByKey[k, default: 0]
        if let prev = latestTextByKey[k], prev == trimmed {
            return max(0, currentCount - 1)
        }

        let nextIdx = currentCount
        latestTextByKey[k] = trimmed
        revisionCountByKey[k] = nextIdx + 1
        totalRevisionsCount += 1

        var stmt: OpaquePointer?
        let sql = """
        INSERT INTO message_revisions (chat_id, msg_id, rev_index, content_text, media_summary, captured_at)
        VALUES (?, ?, ?, ?, ?, ?);
        """
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            sqlite3_bind_int64(stmt, 1, chatId)
            sqlite3_bind_int64(stmt, 2, messageId)
            sqlite3_bind_int(stmt, 3, Int32(nextIdx))
            sqlite3_bind_text(stmt, 4, (trimmed as NSString).utf8String, -1, transient)
            if let m = mediaSummary {
                sqlite3_bind_text(stmt, 5, (m as NSString).utf8String, -1, transient)
            } else {
                sqlite3_bind_null(stmt, 5)
            }
            sqlite3_bind_double(stmt, 6, timestamp)
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }

        if nextIdx > 0 {
            recomputeCounters()
            vaultRevisionTick &+= 1
        }
        return nextIdx
    }

    public func editCount(chatId: Int64, messageId: Int64) -> Int {
        max(0, revisionCountByKey[key(chatId, messageId), default: 0] - 1)
    }

    public func revisions(chatId: Int64, messageId: Int64) -> [MessageRevisionRecord] {
        guard let db else { return [] }
        var list: [MessageRevisionRecord] = []
        var stmt: OpaquePointer?
        let sql = "SELECT rev_index, content_text, media_summary, captured_at FROM message_revisions WHERE chat_id = ? AND msg_id = ? ORDER BY rev_index ASC;"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_int64(stmt, 1, chatId)
            sqlite3_bind_int64(stmt, 2, messageId)
            while sqlite3_step(stmt) == SQLITE_ROW {
                let idx = Int(sqlite3_column_int(stmt, 0))
                let txt = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
                let med = sqlite3_column_text(stmt, 2).map { String(cString: $0) }
                let ts = sqlite3_column_double(stmt, 3)
                list.append(MessageRevisionRecord(
                    chatId: chatId,
                    messageId: messageId,
                    revisionIndex: idx,
                    text: txt,
                    mediaSummary: med,
                    capturedAt: ts
                ))
            }
            sqlite3_finalize(stmt)
        }
        return list
    }

    public func allEditedMessageItems() -> [(chatId: Int64, messageId: Int64, edits: Int, latestText: String)] {
        revisionCountByKey
            .filter { $0.value > 1 }
            .compactMap { entry in
                let parts = entry.key.split(separator: ":")
                guard parts.count == 2,
                      let cid = Int64(parts[0]),
                      let mid = Int64(parts[1]) else { return nil }
                return (cid, mid, entry.value - 1, latestTextByKey[entry.key] ?? "")
            }
            .sorted { $0.messageId > $1.messageId }
    }

    public var databaseFileSizeKB: Double {
        let size = (try? FileManager.default.attributesOfItem(atPath: dbURL.path)[.size] as? UInt64) ?? 0
        return Double(size) / 1024.0
    }

    public func clearAll() {
        deletedMap.removeAll()
        latestTextByKey.removeAll()
        revisionCountByKey.removeAll()
        totalRevisionsCount = 0
        if let db {
            sqlite3_exec(db, "DELETE FROM rescued_deleted; DELETE FROM message_revisions; VACUUM;", nil, nil, nil)
        }
        recomputeCounters()
        vaultRevisionTick &+= 1
    }
}
