import Foundation
import UIKit
import TDLibKit

public enum LGAuthStep: Equatable {
    case initializing
    case needsApiKeys
    case waitPhone
    case waitQrConfirmation(link: String)
    case waitCode(deliverySummary: String)
    case waitPassword(hint: String)
    case waitRegistration
    case ready
}

public struct ChatSummaryItem: Identifiable, Equatable {
    public let id: Int64
    public var title: String
    public var subtitle: String
    public var timestamp: Int
    public var unreadCount: Int
    public var isPinned: Bool
    public var isArchived: Bool
    public var orderMain: Int64
    public var orderArchive: Int64
    public var avatarFileId: Int?
    public var lastMessageDeleted: Bool
    public var lastMessageEdited: Bool
}

public struct ChatDisplayMessage: Identifiable, Equatable {
    public let id: Int64
    public let chatId: Int64
    public var senderName: String
    public var isOutgoing: Bool
    public var date: Int
    public var editDate: Int
    public var text: String
    public var mediaBadge: String?
    public var photoFileId: Int?
    public var fallbackPhotoPath: String?
    public var replyToMessageId: Int64?
    public var isRead: Bool
    public var isSending: Bool
    public var isDeleted: Bool
    public var editCount: Int
}

@MainActor
public final class TelegramService: ObservableObject {
    public static let shared = TelegramService()

    @Published public private(set) var authStep: LGAuthStep = .initializing
    @Published public var authError: String?
    @Published public private(set) var isBusy: Bool = false

    @Published public private(set) var currentUser: User?
    @Published public private(set) var mainChats: [ChatSummaryItem] = []
    @Published public private(set) var archivedChats: [ChatSummaryItem] = []
    @Published public private(set) var messagesByChat: [Int64: [ChatDisplayMessage]] = [:]
    @Published public private(set) var downloadedFiles: [Int: String] = [:]

    private var manager: TDLibClientManager?
    private var client: TDLibClient?
    private var awaitingTdlibParameters: Bool = false

    private var rawChats: [Int64: Chat] = [:]
    private var rawMessages: [Int64: [Int64: Message]] = [:]
    private var usersCache: [Int64: User] = [:]
    private var requestedDownloads: Set<Int> = []
    private var activeOpenChatId: Int64?

    private init() {}

    public func startIfNeeded() {
        guard manager == nil else { return }
        let mgr = TDLibClientManager()
        self.manager = mgr

        let tdClient = mgr.createClient { [weak self] data, client in
            guard let update = try? client.decoder.decode(Update.self, from: data) else { return }
            Task { @MainActor [weak self] in
                self?.handleTDUpdate(update)
            }
        }
        self.client = tdClient
        _ = try? tdClient.execute(query: DTO(SetLogVerbosityLevel(newVerbosityLevel: 1)))
    }

    // MARK: - Update Router

    private func handleTDUpdate(_ update: Update) {
        switch update {
        case .updateAuthorizationState(let stateUpdate):
            handleAuthState(stateUpdate.authorizationState)

        case .updateUser(let u):
            usersCache[u.user.id] = u.user
            if u.user.id == currentUser?.id {
                currentUser = u.user
            }

        case .updateNewChat(let c):
            rawChats[c.chat.id] = c.chat
            if let smallFile = c.chat.photo?.small {
                cacheOrDownloadFile(smallFile, priority: 8)
            }
            rebuildChatLists()

        case .updateChatTitle(let u):
            rebuildChatItemAfterFetch(chatId: u.chatId)

        case .updateChatPhoto(let u):
            if let small = u.photo?.small {
                cacheOrDownloadFile(small, priority: 8)
            }
            rebuildChatItemAfterFetch(chatId: u.chatId)

        case .updateChatPosition(let u):
            if var chat = rawChats[u.chatId] {
                var updatedPositions = chat.positions.filter { !sameChatList($0.list, u.position.list) }
                if u.position.order.rawValue != 0 {
                    updatedPositions.append(u.position)
                }
                chat = replacePositions(in: chat, with: updatedPositions)
                rawChats[u.chatId] = chat
                rebuildChatLists()
            } else {
                rebuildChatItemAfterFetch(chatId: u.chatId)
            }

        case .updateChatLastMessage(let u):
            if let msg = u.lastMessage {
                ingestMessage(msg)
            }
            rebuildChatItemAfterFetch(chatId: u.chatId)

        case .updateChatReadInbox(let u):
            rebuildChatItemAfterFetch(chatId: u.chatId)

        case .updateChatReadOutbox(let u):
            rebuildChatItemAfterFetch(chatId: u.chatId)
            refreshDisplayMessages(forChat: u.chatId)

        case .updateNewMessage(let u):
            ingestMessage(u.message)
            refreshDisplayMessages(forChat: u.message.chatId)
            if activeOpenChatId == u.message.chatId && !AppSettings.shared.ghostReadMode {
                markMessagesViewed(chatId: u.message.chatId, messageIds: [u.message.id])
            }

        case .updateMessageSendSucceeded(let u):
            rawMessages[u.message.chatId]?[u.oldMessageId] = nil
            ingestMessage(u.message)
            refreshDisplayMessages(forChat: u.message.chatId)

        case .updateMessageContent(let u):
            handleMessageContentChanged(chatId: u.chatId, messageId: u.messageId, newContent: u.newContent)

        case .updateMessageEdited(let u):
            rebuildChatItemAfterFetch(chatId: u.chatId)
            Task { [weak self] in
                guard let self, let client = self.client else { return }
                if let refreshed = try? await client.getMessage(chatId: u.chatId, messageId: u.messageId) {
                    await MainActor.run {
                        self.ingestMessage(refreshed)
                        self.refreshDisplayMessages(forChat: u.chatId)
                    }
                }
            }

        case .updateDeleteMessages(let u):
            handleMessagesDeleted(u)

        case .updateFile(let u):
            if u.file.local.isDownloadingCompleted && !u.file.local.path.isEmpty {
                downloadedFiles[u.file.id] = u.file.local.path
            }

        default:
            break
        }
    }

    // MARK: - Auth Flow

    private func handleAuthState(_ state: AuthorizationState) {
        authError = nil
        switch state {
        case .authorizationStateWaitTdlibParameters:
            awaitingTdlibParameters = true
            submitTdlibParametersIfAvailable()

        case .authorizationStateWaitPhoneNumber:
            awaitingTdlibParameters = false
            authStep = .waitPhone

        case .authorizationStateWaitOtherDeviceConfirmation(let info):
            authStep = .waitQrConfirmation(link: info.link)

        case .authorizationStateWaitCode(let info):
            let dest = info.codeInfo.phoneNumber
            authStep = .waitCode(deliverySummary: "Код отправлен на \(dest) (проверь Telegram на другом устройстве или SMS)")

        case .authorizationStateWaitPassword(let info):
            authStep = .waitPassword(hint: info.passwordHint)

        case .authorizationStateWaitRegistration:
            authStep = .waitRegistration

        case .authorizationStateReady:
            awaitingTdlibParameters = false
            authStep = .ready
            Task {
                await bootstrapAuthorizedSession()
            }

        case .authorizationStateClosed:
            manager = nil
            client = nil
            rawChats.removeAll()
            rawMessages.removeAll()
            mainChats.removeAll()
            archivedChats.removeAll()
            messagesByChat.removeAll()
            currentUser = nil
            authStep = .initializing
            startIfNeeded()

        default:
            break
        }
    }

    public func submitTdlibParametersIfAvailable() {
        guard awaitingTdlibParameters, let client else { return }
        guard let creds = AppSettings.shared.resolvedApiCredentials else {
            authStep = .needsApiKeys
            return
        }

        isBusy = true
        authError = nil

        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dbDir = docs.appendingPathComponent("tdlib_db", isDirectory: true).path
        let filesDir = docs.appendingPathComponent("tdlib_files", isDirectory: true).path

        Task {
            do {
                _ = try await client.setTdlibParameters(
                    apiHash: creds.apiHash,
                    apiId: creds.apiId,
                    applicationVersion: "0.2.0",
                    databaseDirectory: dbDir,
                    databaseEncryptionKey: Data(),
                    deviceModel: UIDevice.current.model,
                    filesDirectory: filesDir,
                    systemLanguageCode: Locale.current.language.languageCode?.identifier ?? "ru",
                    systemVersion: UIDevice.current.systemVersion,
                    useChatInfoDatabase: true,
                    useFileDatabase: true,
                    useMessageDatabase: true,
                    useSecretChats: false,
                    useTestDc: false
                )
            } catch {
                self.authError = "Ошибка параметров API: \(error.localizedDescription)"
                self.authStep = .needsApiKeys
            }
            self.isBusy = false
        }
    }

    public func sendPhoneNumber(_ phone: String) {
        guard let client else { return }
        let cleaned = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            authError = "Введите номер телефона в международном формате (+7..., +998...)"
            return
        }
        isBusy = true
        authError = nil
        Task {
            do {
                _ = try await client.setAuthenticationPhoneNumber(phoneNumber: cleaned, settings: nil)
            } catch {
                self.authError = error.localizedDescription
            }
            self.isBusy = false
        }
    }

    public func requestQrLogin() {
        guard let client else { return }
        isBusy = true
        authError = nil
        Task {
            do {
                _ = try await client.requestQrCodeAuthentication(otherUserIds: [])
            } catch {
                self.authError = error.localizedDescription
            }
            self.isBusy = false
        }
    }

    public func submitAuthCode(_ code: String) {
        guard let client else { return }
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        isBusy = true
        authError = nil
        Task {
            do {
                _ = try await client.checkAuthenticationCode(code: cleaned)
            } catch {
                self.authError = "Неверный код: \(error.localizedDescription)"
            }
            self.isBusy = false
        }
    }

    public func submit2FAPassword(_ password: String) {
        guard let client else { return }
        isBusy = true
        authError = nil
        Task {
            do {
                _ = try await client.checkAuthenticationPassword(password: password)
            } catch {
                self.authError = "Неверный облачный пароль: \(error.localizedDescription)"
            }
            self.isBusy = false
        }
    }

    public func submitRegistration(firstName: String, lastName: String) {
        guard let client else { return }
        isBusy = true
        authError = nil
        Task {
            do {
                _ = try await client.registerUser(
                    disableNotification: false,
                    firstName: firstName,
                    lastName: lastName
                )
            } catch {
                self.authError = error.localizedDescription
            }
            self.isBusy = false
        }
    }

    public func logOutAccount() {
        guard let client else { return }
        Task {
            _ = try? await client.logOut()
        }
    }

    // MARK: - Authorized Session & Chats

    private func bootstrapAuthorizedSession() async {
        guard let client else { return }
        if let me = try? await client.getMe() {
            self.currentUser = me
            self.usersCache[me.id] = me
            if let small = me.profilePhoto?.small {
                cacheOrDownloadFile(small, priority: 16)
            }
        }
        _ = try? await client.loadChats(chatList: .chatListMain, limit: 60)
        _ = try? await client.loadChats(chatList: .chatListArchive, limit: 30)
    }

    public func loadMoreChats() {
        guard let client else { return }
        Task {
            _ = try? await client.loadChats(chatList: .chatListMain, limit: 50)
        }
    }

    private func rebuildChatItemAfterFetch(chatId: Int64) {
        guard let client else { return }
        Task {
            if let fresh = try? await client.getChat(chatId: chatId) {
                self.rawChats[chatId] = fresh
                if let small = fresh.photo?.small {
                    self.cacheOrDownloadFile(small, priority: 6)
                }
                self.rebuildChatLists()
            }
        }
    }

    private func sameChatList(_ a: ChatList, _ b: ChatList) -> Bool {
        switch (a, b) {
        case (.chatListMain, .chatListMain), (.chatListArchive, .chatListArchive):
            return true
        case (.chatListFolder(let fa), .chatListFolder(let fb)):
            return fa.chatFolderId == fb.chatFolderId
        default:
            return false
        }
    }

    private func replacePositions(in chat: Chat, with newPositions: [ChatPosition]) -> Chat {
        Chat(
            accentColorId: chat.accentColorId,
            actionBar: chat.actionBar,
            availableReactions: chat.availableReactions,
            background: chat.background,
            backgroundCustomEmojiId: chat.backgroundCustomEmojiId,
            blockList: chat.blockList,
            businessBotManageBar: chat.businessBotManageBar,
            canBeDeletedForAllUsers: chat.canBeDeletedForAllUsers,
            canBeDeletedOnlyForSelf: chat.canBeDeletedOnlyForSelf,
            canBeReported: chat.canBeReported,
            chatLists: chat.chatLists,
            clientData: chat.clientData,
            defaultDisableNotification: chat.defaultDisableNotification,
            draftMessage: chat.draftMessage,
            emojiStatus: chat.emojiStatus,
            hasProtectedContent: chat.hasProtectedContent,
            hasScheduledMessages: chat.hasScheduledMessages,
            hasWelcomeMessages: chat.hasWelcomeMessages,
            id: chat.id,
            isMarkedAsUnread: chat.isMarkedAsUnread,
            isTranslatable: chat.isTranslatable,
            lastMessage: chat.lastMessage,
            lastReadInboxMessageId: chat.lastReadInboxMessageId,
            lastReadOutboxMessageId: chat.lastReadOutboxMessageId,
            messageAutoDeleteTime: chat.messageAutoDeleteTime,
            messageSenderId: chat.messageSenderId,
            notificationSettings: chat.notificationSettings,
            pendingJoinRequests: chat.pendingJoinRequests,
            permissions: chat.permissions,
            photo: chat.photo,
            positions: newPositions,
            profileAccentColorId: chat.profileAccentColorId,
            profileBackgroundCustomEmojiId: chat.profileBackgroundCustomEmojiId,
            replyMarkupMessageId: chat.replyMarkupMessageId,
            textCompositionParameters: chat.textCompositionParameters,
            theme: chat.theme,
            title: chat.title,
            type: chat.type,
            unreadCount: chat.unreadCount,
            unreadMentionCount: chat.unreadMentionCount,
            unreadPollVoteCount: chat.unreadPollVoteCount,
            unreadReactionCount: chat.unreadReactionCount,
            upgradedGiftColors: chat.upgradedGiftColors,
            videoChat: chat.videoChat,
            viewAsTopics: chat.viewAsTopics
        )
    }

    private func rebuildChatLists() {
        var mainList: [ChatSummaryItem] = []
        var archiveList: [ChatSummaryItem] = []
        let vault = LiquidVaultStore.shared

        for chat in rawChats.values {
            var mainOrder: Int64 = 0
            var mainPinned = false
            var archiveOrder: Int64 = 0
            var archivePinned = false

            for pos in chat.positions {
                switch pos.list {
                case .chatListMain:
                    mainOrder = pos.order.rawValue
                    mainPinned = pos.isPinned
                case .chatListArchive:
                    archiveOrder = pos.order.rawValue
                    archivePinned = pos.isPinned
                default:
                    break
                }
            }

            let (subText, mediaTag) = extractTextAndMedia(from: chat.lastMessage?.content)
            let preview = [mediaTag, subText.isEmpty ? nil : subText].compactMap { $0 }.joined(separator: " ")
            let lastId = chat.lastMessage?.id ?? 0
            let isDel = lastId != 0 && vault.isDeleted(chatId: chat.id, messageId: lastId)
            let isEd = lastId != 0 && (vault.editCount(chatId: chat.id, messageId: lastId) > 0 || (chat.lastMessage?.editDate ?? 0) > 0)

            let summary = ChatSummaryItem(
                id: chat.id,
                title: chat.title.isEmpty ? "Избранное" : chat.title,
                subtitle: preview.isEmpty ? "Нет сообщений" : preview,
                timestamp: chat.lastMessage?.date ?? 0,
                unreadCount: chat.unreadCount,
                isPinned: mainOrder > 0 ? mainPinned : archivePinned,
                isArchived: archiveOrder > 0 && mainOrder == 0,
                orderMain: mainOrder,
                orderArchive: archiveOrder,
                avatarFileId: chat.photo?.small.id,
                lastMessageDeleted: isDel,
                lastMessageEdited: isEd
            )

            if mainOrder > 0 {
                mainList.append(summary)
            } else if archiveOrder > 0 {
                archiveList.append(summary)
            }
        }

        mainChats = mainList.sorted { ($0.orderMain, $0.id) > ($1.orderMain, $1.id) }
        archivedChats = archiveList.sorted { ($0.orderArchive, $0.id) > ($1.orderArchive, $1.id) }
    }

    // MARK: - Conversation, Anti-Delete & Anti-Edit

    public func openConversation(chatId: Int64) {
        activeOpenChatId = chatId
        refreshDisplayMessages(forChat: chatId)
        guard let client else { return }

        Task {
            _ = try? await client.openChat(chatId: chatId)
            await fetchHistoryBatch(chatId: chatId, fromMessageId: 0, limit: 50)
            // TDLib often returns only cached local items on first call; fetch a second batch from oldest loaded ID
            if let oldest = self.rawMessages[chatId]?.keys.min() {
                await fetchHistoryBatch(chatId: chatId, fromMessageId: oldest, limit: 50)
            }
            if !AppSettings.shared.ghostReadMode,
               let allIds = self.rawMessages[chatId]?.keys {
                self.markMessagesViewed(chatId: chatId, messageIds: Array(allIds))
            }
        }
    }

    public func closeConversation(chatId: Int64) {
        if activeOpenChatId == chatId {
            activeOpenChatId = nil
        }
        guard let client else { return }
        Task {
            _ = try? await client.closeChat(chatId: chatId)
        }
    }

    public func loadOlderMessages(chatId: Int64) {
        let oldestId = rawMessages[chatId]?.keys.min() ?? 0
        guard oldestId != 0 else { return }
        Task {
            await fetchHistoryBatch(chatId: chatId, fromMessageId: oldestId, limit: 40)
        }
    }

    private func fetchHistoryBatch(chatId: Int64, fromMessageId: Int64, limit: Int) async {
        guard let client else { return }
        guard let res = try? await client.getChatHistory(
            chatId: chatId,
            fromMessageId: fromMessageId,
            limit: limit,
            offset: 0,
            onlyLocal: false
        ) else { return }

        for msg in res.messages ?? [] {
            ingestMessage(msg)
        }
        refreshDisplayMessages(forChat: chatId)
    }

    public func sendTextMessage(chatId: Int64, text: String, replyToMessageId: Int64? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let client else { return }

        let content: InputMessageContent = .inputMessageText(
            InputMessageText(
                clearDraft: true,
                linkPreviewOptions: nil,
                text: FormattedText(entities: [], text: trimmed)
            )
        )

        var replyTo: InputMessageReplyTo?
        if let rid = replyToMessageId {
            replyTo = .inputMessageReplyToMessage(
                InputMessageReplyToMessage(
                    checklistTaskId: 0,
                    messageId: rid,
                    pollOptionId: "",
                    quote: nil
                )
            )
        }

        Task {
            if let sent = try? await client.sendMessage(
                chatId: chatId,
                inputMessageContent: content,
                options: nil,
                replyMarkup: nil,
                replyTo: replyTo,
                topicId: nil
            ) {
                self.ingestMessage(sent)
                self.refreshDisplayMessages(forChat: chatId)
            }
        }
    }

    private func markMessagesViewed(chatId: Int64, messageIds: [Int64]) {
        guard !messageIds.isEmpty, let client else { return }
        Task {
            _ = try? await client.viewMessages(
                chatId: chatId,
                forceRead: true,
                messageIds: messageIds,
                source: nil
            )
        }
    }

    private func ingestMessage(_ msg: Message) {
        var chatMap = rawMessages[msg.chatId] ?? [:]
        chatMap[msg.id] = msg
        rawMessages[msg.chatId] = chatMap

        // Ensure sender user is cached
        if case .messageSenderUser(let uSender) = msg.senderId, usersCache[uSender.userId] == nil {
            let uid = uSender.userId
            Task { [weak self] in
                guard let self, let client = self.client else { return }
                if let user = try? await client.getUser(userId: uid) {
                    self.usersCache[uid] = user
                    self.refreshDisplayMessages(forChat: msg.chatId)
                }
            }
        }

        // Download photo attachment if present
        if case .messagePhoto(let p) = msg.content, let best = p.photo.sizes.last {
            cacheOrDownloadFile(best.photo, priority: 12)
        }

        // Record baseline text snapshot in LiquidVaultStore for Anti-Edit diffing
        let (txt, media) = extractTextAndMedia(from: msg.content)
        LiquidVaultStore.shared.recordSnapshot(
            chatId: msg.chatId,
            messageId: msg.id,
            text: txt,
            mediaSummary: media,
            timestamp: TimeInterval(msg.editDate > 0 ? msg.editDate : msg.date)
        )
    }

    private func handleMessageContentChanged(chatId: Int64, messageId: Int64, newContent: MessageContent) {
        let (newText, newMedia) = extractTextAndMedia(from: newContent)
        LiquidVaultStore.shared.recordSnapshot(
            chatId: chatId,
            messageId: messageId,
            text: newText,
            mediaSummary: newMedia,
            timestamp: Date().timeIntervalSince1970
        )

        Task { [weak self] in
            guard let self, let client = self.client else { return }
            if let updated = try? await client.getMessage(chatId: chatId, messageId: messageId) {
                self.ingestMessage(updated)
            }
            self.refreshDisplayMessages(forChat: chatId)
        }
    }

    private func handleMessagesDeleted(_ u: UpdateDeleteMessages) {
        // Ignore temporary TDLib memory cache evictions (`fromCache == true`)
        guard u.isPermanent && !u.fromCache else { return }

        if !AppSettings.shared.antiDeleteEnabled {
            for mid in u.messageIds {
                rawMessages[u.chatId]?[mid] = nil
            }
            refreshDisplayMessages(forChat: u.chatId)
            return
        }

        // ANTI-DELETE ACTIVE: Rescue every deleted message into LiquidVaultStore and KEEP it in chat!
        let chatTitle = rawChats[u.chatId]?.title ?? "Чат #\(u.chatId)"
        let now = Date().timeIntervalSince1970

        for mid in u.messageIds {
            if let existing = rawMessages[u.chatId]?[mid] {
                let (txt, media) = extractTextAndMedia(from: existing.content)
                var photoPath: String?
                if case .messagePhoto(let p) = existing.content,
                   let fid = p.photo.sizes.last?.photo.id {
                    photoPath = downloadedFiles[fid]
                }

                let rescued = RescuedDeletedMessage(
                    chatId: u.chatId,
                    chatTitle: chatTitle,
                    messageId: mid,
                    senderName: resolveSenderName(existing.senderId),
                    isOutgoing: existing.isOutgoing,
                    originalDate: existing.date,
                    deletedAt: now,
                    text: txt,
                    mediaLabel: media,
                    photoLocalPath: photoPath
                )
                LiquidVaultStore.shared.saveDeletedMessage(rescued)
            } else {
                // Message was off-screen; record ID marker + recover last snapshot from revision table if available
                let revs = LiquidVaultStore.shared.revisions(chatId: u.chatId, messageId: mid)
                let fallbackText = revs.last?.text ?? "[Сообщение удалено собеседником до загрузки текста в кэш]"
                let rescued = RescuedDeletedMessage(
                    chatId: u.chatId,
                    chatTitle: chatTitle,
                    messageId: mid,
                    senderName: chatTitle,
                    isOutgoing: false,
                    originalDate: Int(revs.first?.capturedAt ?? now),
                    deletedAt: now,
                    text: fallbackText,
                    mediaLabel: revs.last?.mediaSummary,
                    photoLocalPath: nil
                )
                LiquidVaultStore.shared.saveDeletedMessage(rescued)
            }
        }

        refreshDisplayMessages(forChat: u.chatId)
        rebuildChatLists()
    }

    private func refreshDisplayMessages(forChat chatId: Int64) {
        let vault = LiquidVaultStore.shared
        let chat = rawChats[chatId]
        let lastReadOutbox = chat?.lastReadOutboxMessageId ?? 0

        var combined: [Int64: ChatDisplayMessage] = [:]

        // 1. Live messages currently in memory / TDLib history
        if let map = rawMessages[chatId] {
            for msg in map.values {
                let (txt, media) = extractTextAndMedia(from: msg.content)
                var pFileId: Int?
                if case .messagePhoto(let p) = msg.content {
                    pFileId = p.photo.sizes.last?.photo.id
                }
                var replyId: Int64?
                if case .messageReplyToMessage(let r) = msg.replyTo {
                    replyId = r.messageId
                }

                let vaultEdits = vault.editCount(chatId: chatId, messageId: msg.id)
                let effectiveEdits = max(vaultEdits, msg.editDate > 0 ? 1 : 0)

                combined[msg.id] = ChatDisplayMessage(
                    id: msg.id,
                    chatId: chatId,
                    senderName: resolveSenderName(msg.senderId),
                    isOutgoing: msg.isOutgoing,
                    date: msg.date,
                    editDate: msg.editDate,
                    text: txt,
                    mediaBadge: media,
                    photoFileId: pFileId,
                    fallbackPhotoPath: vault.deletedRecord(chatId: chatId, messageId: msg.id)?.photoLocalPath,
                    replyToMessageId: replyId,
                    isRead: msg.id <= lastReadOutbox,
                    isSending: msg.sendingState != nil,
                    isDeleted: vault.isDeleted(chatId: chatId, messageId: msg.id),
                    editCount: effectiveEdits
                )
            }
        }

        // 2. Re-inject rescued deleted messages that TDLib purged from its own database across restarts!
        if AppSettings.shared.antiDeleteEnabled {
            for rescued in vault.rescuedMessages(forChat: chatId) where combined[rescued.messageId] == nil {
                combined[rescued.messageId] = ChatDisplayMessage(
                    id: rescued.messageId,
                    chatId: chatId,
                    senderName: rescued.senderName,
                    isOutgoing: rescued.isOutgoing,
                    date: rescued.originalDate,
                    editDate: 0,
                    text: rescued.text,
                    mediaBadge: rescued.mediaLabel,
                    photoFileId: nil,
                    fallbackPhotoPath: rescued.photoLocalPath,
                    replyToMessageId: nil,
                    isRead: true,
                    isSending: false,
                    isDeleted: true,
                    editCount: vault.editCount(chatId: chatId, messageId: rescued.messageId)
                )
            }
        }

        messagesByChat[chatId] = combined.values.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.id < $1.id
        }
    }

    // MARK: - Helpers

    private func cacheOrDownloadFile(_ file: File, priority: Int) {
        if file.local.isDownloadingCompleted && !file.local.path.isEmpty {
            downloadedFiles[file.id] = file.local.path
            return
        }
        guard file.local.canBeDownloaded, !requestedDownloads.contains(file.id), let client else { return }
        requestedDownloads.insert(file.id)
        Task {
            if let f = try? await client.downloadFile(
                fileId: file.id,
                limit: 0,
                offset: 0,
                priority: priority,
                synchronous: false
            ), f.local.isDownloadingCompleted, !f.local.path.isEmpty {
                self.downloadedFiles[f.id] = f.local.path
            }
        }
    }

    private func resolveSenderName(_ sender: MessageSender) -> String {
        switch sender {
        case .messageSenderUser(let u):
            if let user = usersCache[u.userId] {
                let full = "\(user.firstName) \(user.lastName)".trimmingCharacters(in: .whitespaces)
                return full.isEmpty ? "User #\(u.userId)" : full
            }
            return "User"
        case .messageSenderChat(let c):
            return rawChats[c.chatId]?.title ?? "Канал"
        }
    }

    private func extractTextAndMedia(from content: MessageContent?) -> (text: String, media: String?) {
        guard let content else { return ("", nil) }
        switch content {
        case .messageText(let t):
            return (t.text.text, nil)
        case .messagePhoto(let p):
            return (p.caption.text, "📷 Фото")
        case .messageVideo(let v):
            return (v.caption.text, "🎬 Видео")
        case .messageVoiceNote(let vn):
            return (vn.caption.text, "🎤 Голосовое (\(vn.voiceNote.duration)с)")
        case .messageVideoNote:
            return ("", "⭕️ Видеосообщение")
        case .messageSticker(let s):
            return ("", "\(s.sticker.emoji) Стикер")
        case .messageDocument(let d):
            return (d.caption.text, "📎 \(d.document.fileName)")
        case .messageAnimation(let a):
            return (a.caption.text, "🎞 GIF")
        case .messageAudio(let au):
            return (au.caption.text, "🎵 Аудио")
        case .messageAnimatedEmoji(let ae):
            return (ae.emoji, nil)
        case .messagePoll(let pl):
            return (pl.poll.question.text, "📊 Опрос")
        case .messageCall:
            return ("", "📞 Звонок")
        default:
            return ("", "✨ Медиа / Сервисное сообщение")
        }
    }
}
