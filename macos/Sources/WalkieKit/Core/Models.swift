import Foundation

/// Opaque identifiers issued by the relay. Never parse them.
public typealias UserID = String
public typealias RoomID = String
public typealias MessageID = String
public typealias ThreadID = String

public enum Presence: String, Codable, Sendable {
    case active, idle
}

public struct Member: Codable, Identifiable, Hashable, Sendable {
    public var userId: UserID
    public var displayName: String
    public var presence: Presence
    public var lastActiveAt: Date

    public var id: UserID { userId }

    /// Token used for @mentions: the display name with whitespace removed.
    public var mentionHandle: String { displayName.filter { !$0.isWhitespace } }

    public var initials: String {
        let parts = displayName.split(whereSeparator: { $0.isWhitespace })
        let letters = parts.prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    public init(userId: UserID, displayName: String, presence: Presence = .active, lastActiveAt: Date = Date()) {
        self.userId = userId
        self.displayName = displayName
        self.presence = presence
        self.lastActiveAt = lastActiveAt
    }
}

public enum MessageKind: String, Codable, Sendable {
    case normal
    case confirmation
    /// Server-generated ephemeral note, e.g. "Ana deleted thread".
    case system
    case threadReply = "thread_reply"
}

public struct ChatMessage: Codable, Identifiable, Hashable, Sendable {
    public var id: MessageID
    public var roomId: RoomID
    public var kind: MessageKind
    public var senderId: UserID
    public var senderName: String
    public var text: String
    public var mentions: [UserID]
    public var sentAt: Date
    /// Set when this is a confirmation sent inside a thread; its id is then the reply's id.
    public var threadId: ThreadID?

    public init(id: MessageID, roomId: RoomID, kind: MessageKind, senderId: UserID, senderName: String,
                text: String, mentions: [UserID] = [], sentAt: Date = Date(), threadId: ThreadID? = nil) {
        self.id = id
        self.roomId = roomId
        self.kind = kind
        self.senderId = senderId
        self.senderName = senderName
        self.text = text
        self.mentions = mentions
        self.sentAt = sentAt
        self.threadId = threadId
    }
}

public struct PendingConfirmation: Codable, Identifiable, Hashable, Sendable {
    public var message: ChatMessage
    public var expectedUserIds: [UserID]
    public var confirmedUserIds: [UserID]
    public var createdAt: Date

    public var id: MessageID { message.id }

    public init(message: ChatMessage, expectedUserIds: [UserID], confirmedUserIds: [UserID] = [], createdAt: Date = Date()) {
        self.message = message
        self.expectedUserIds = expectedUserIds
        self.confirmedUserIds = confirmedUserIds
        self.createdAt = createdAt
    }

    public func hasConfirmed(_ userId: UserID) -> Bool { confirmedUserIds.contains(userId) }

    /// True when `userId` still owes a confirmation.
    public func awaitsConfirmation(from userId: UserID) -> Bool {
        message.senderId != userId && !confirmedUserIds.contains(userId)
    }
}

public struct ThreadReply: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var senderId: UserID
    public var senderName: String
    public var text: String
    public var sentAt: Date
    /// True when the reply was sent as a confirmation. Absent on ordinary replies.
    public var requiresConfirmation: Bool?

    public init(id: String, senderId: UserID, senderName: String, text: String, sentAt: Date = Date(),
                requiresConfirmation: Bool? = nil) {
        self.id = id
        self.senderId = senderId
        self.senderName = senderName
        self.text = text
        self.sentAt = sentAt
        self.requiresConfirmation = requiresConfirmation
    }
}

public struct MiniThread: Codable, Identifiable, Hashable, Sendable {
    public var id: ThreadID
    public var roomId: RoomID
    public var root: ChatMessage
    public var replies: [ThreadReply]
    public var createdAt: Date
    public var createdBy: UserID

    public init(id: ThreadID, roomId: RoomID, root: ChatMessage, replies: [ThreadReply] = [], createdAt: Date = Date(), createdBy: UserID) {
        self.id = id
        self.roomId = roomId
        self.root = root
        self.replies = replies
        self.createdAt = createdAt
        self.createdBy = createdBy
    }
}

public struct RoomInfo: Codable, Hashable, Sendable {
    public var roomId: RoomID
    public var roomCode: String

    public init(roomId: RoomID, roomCode: String) {
        self.roomId = roomId
        self.roomCode = roomCode
    }
}

public struct RoomLimits: Codable, Hashable, Sendable {
    public var maxMessageChars: Int

    public init(maxMessageChars: Int) {
        self.maxMessageChars = maxMessageChars
    }

    public static let defaults = RoomLimits(maxMessageChars: AppConstants.defaultMaxMessageChars)
}

/// What a reply is aimed at: an ephemeral message (promotes it to a thread) or an existing thread.
public enum ReplyTarget: Hashable, Sendable {
    case message(ChatMessage)
    case thread(id: ThreadID, root: ChatMessage)

    public var root: ChatMessage {
        switch self {
        case .message(let m): return m
        case .thread(_, let root): return root
        }
    }
}
