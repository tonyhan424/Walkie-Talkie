import Foundation

// Wire protocol shared with the relay (server/src/protocol.js).
// Every frame is JSON: { "type": String, "data": Object }. Timestamps are epoch milliseconds.

public enum WireCoding {
    public static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .millisecondsSince1970
        return e
    }

    public static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .millisecondsSince1970
        return d
    }
}

/// Credentials produced by an `AuthProvider` and sent with `join_room`.
public struct AuthCredentials: Codable, Hashable, Sendable {
    public var provider: String
    public var userId: UserID?
    public var displayName: String
    /// Opaque token for verified providers (e.g. a Google ID token in v2).
    public var token: String?

    public init(provider: String, userId: UserID?, displayName: String, token: String? = nil) {
        self.provider = provider
        self.userId = userId
        self.displayName = displayName
        self.token = token
    }
}

// MARK: - Client -> Server

public enum ClientEvent: Sendable, Equatable {
    case joinRoom(code: String?, create: Bool, auth: AuthCredentials)
    case leaveRoom
    case presenceUpdate(Presence)
    case sendMessage(clientMessageId: String, text: String, requiresConfirmation: Bool, mentions: [UserID])
    case confirmMessage(messageId: MessageID)
    case replyThread(clientMessageId: String, threadId: ThreadID?, messageId: MessageID?, text: String)
    case closeThread(threadId: ThreadID)
    case heartbeat

    public var type: String {
        switch self {
        case .joinRoom: return "join_room"
        case .leaveRoom: return "leave_room"
        case .presenceUpdate: return "presence_update"
        case .sendMessage: return "send_message"
        case .confirmMessage: return "confirm_message"
        case .replyThread: return "reply_thread"
        case .closeThread: return "close_thread"
        case .heartbeat: return "heartbeat"
        }
    }

    public func encoded() throws -> Data {
        try WireCoding.makeEncoder().encode(self)
    }
}

extension ClientEvent: Encodable {
    private enum EnvelopeKeys: String, CodingKey { case type, data }

    private struct JoinData: Encodable { let roomCode: String?; let create: Bool; let auth: AuthCredentials }
    private struct PresenceData: Encodable { let state: Presence }
    private struct SendData: Encodable {
        let clientMessageId: String; let text: String; let requiresConfirmation: Bool; let mentions: [UserID]
    }
    private struct ConfirmData: Encodable { let messageId: MessageID }
    private struct ReplyData: Encodable {
        let clientMessageId: String; let threadId: ThreadID?; let messageId: MessageID?; let text: String
    }
    private struct CloseData: Encodable { let threadId: ThreadID }
    private struct Empty: Encodable {}

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: EnvelopeKeys.self)
        try c.encode(type, forKey: .type)
        switch self {
        case let .joinRoom(code, create, auth):
            try c.encode(JoinData(roomCode: code, create: create, auth: auth), forKey: .data)
        case .leaveRoom, .heartbeat:
            try c.encode(Empty(), forKey: .data)
        case let .presenceUpdate(p):
            try c.encode(PresenceData(state: p), forKey: .data)
        case let .sendMessage(cid, text, confirm, mentions):
            try c.encode(SendData(clientMessageId: cid, text: text, requiresConfirmation: confirm, mentions: mentions), forKey: .data)
        case let .confirmMessage(id):
            try c.encode(ConfirmData(messageId: id), forKey: .data)
        case let .replyThread(cid, threadId, messageId, text):
            try c.encode(ReplyData(clientMessageId: cid, threadId: threadId, messageId: messageId, text: text), forKey: .data)
        case let .closeThread(id):
            try c.encode(CloseData(threadId: id), forKey: .data)
        }
    }
}

// MARK: - Server -> Client

public struct RoomSnapshot: Decodable, Sendable, Equatable {
    public var room: RoomInfo
    public var selfMember: Member
    public var members: [Member]
    public var confirmations: [PendingConfirmation]
    public var threads: [MiniThread]
    public var limits: RoomLimits
    public var cooldownUntil: Date
    public var serverTime: Date

    private enum CodingKeys: String, CodingKey {
        case room, selfMember = "self", members, confirmations, threads, limits, cooldownUntil, serverTime
    }
}

public struct PresenceChange: Decodable, Sendable, Equatable {
    public var userId: UserID
    public var presence: Presence
    public var lastActiveAt: Date
}

public struct SendAck: Decodable, Sendable, Equatable {
    public var clientMessageId: String?
    public var message: ChatMessage?
    public var threadId: ThreadID?
    public var cooldownUntil: Date
}

public struct ConfirmationChange: Decodable, Sendable, Equatable {
    public var confirmation: PendingConfirmation
    public var confirmedBy: UserID?

    private enum CodingKeys: String, CodingKey { case confirmedBy }

    public init(from decoder: Decoder) throws {
        confirmation = try PendingConfirmation(from: decoder)
        confirmedBy = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(UserID.self, forKey: .confirmedBy)
    }
}

public struct ThreadChange: Decodable, Sendable, Equatable {
    public enum Reason: String, Decodable, Sendable { case created, reply }
    public var thread: MiniThread
    public var reason: Reason
    public var reply: ThreadReply?
}

public struct ServerError: Decodable, Sendable, Equatable, Error {
    public var code: String
    public var message: String
    public var event: String?
    public var retryAfterMs: Int?

    public var isCooldown: Bool { code == "cooldown" }
}

public enum ServerEvent: Sendable, Equatable {
    case roomJoined(RoomSnapshot)
    case memberJoined(Member)
    case memberLeft(UserID)
    case presenceUpdate(PresenceChange)
    case message(ChatMessage)
    case sendAck(SendAck)
    case confirmationUpdated(ConfirmationChange)
    case confirmationResolved(MessageID)
    case threadUpdated(ThreadChange)
    case threadClosed(threadId: ThreadID, closedBy: UserID)
    case heartbeatAck
    case error(ServerError)
    case unknown(type: String)

    public static func decode(_ data: Data) throws -> ServerEvent {
        try WireCoding.makeDecoder().decode(ServerEvent.self, from: data)
    }
}

extension ServerEvent: Decodable {
    private enum EnvelopeKeys: String, CodingKey { case type, data }
    private struct MemberWrapper: Decodable { let member: Member }
    private struct UserWrapper: Decodable { let userId: UserID }
    private struct MessageWrapper: Decodable { let message: ChatMessage }
    private struct MessageIdWrapper: Decodable { let messageId: MessageID }
    private struct ThreadClosedData: Decodable { let threadId: ThreadID; let closedBy: UserID }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: EnvelopeKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        func data<T: Decodable>(_: T.Type) throws -> T { try c.decode(T.self, forKey: .data) }
        switch type {
        case "room_joined": self = .roomJoined(try data(RoomSnapshot.self))
        case "member_joined": self = .memberJoined(try data(MemberWrapper.self).member)
        case "member_left": self = .memberLeft(try data(UserWrapper.self).userId)
        case "presence_update": self = .presenceUpdate(try data(PresenceChange.self))
        case "message": self = .message(try data(MessageWrapper.self).message)
        case "send_ack": self = .sendAck(try data(SendAck.self))
        case "confirmation_updated": self = .confirmationUpdated(try data(ConfirmationChange.self))
        case "confirmation_resolved": self = .confirmationResolved(try data(MessageIdWrapper.self).messageId)
        case "thread_updated": self = .threadUpdated(try data(ThreadChange.self))
        case "thread_closed":
            let d = try data(ThreadClosedData.self)
            self = .threadClosed(threadId: d.threadId, closedBy: d.closedBy)
        case "heartbeat_ack": self = .heartbeatAck
        case "error": self = .error(try data(ServerError.self))
        default: self = .unknown(type: type)
        }
    }
}
