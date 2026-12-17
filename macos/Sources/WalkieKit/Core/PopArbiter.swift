import Foundation

/// Priority decides whether an incoming pop may replace the one on screen.
public enum PopPriority: Int, Comparable, Sendable {
    /// Normal messages, thread replies and system notes: swapped freely, never queued.
    case ambient = 0
    /// A message that @mentions you: protected from ambient swaps, fades normally.
    case mention = 1
    /// A pending confirmation: pinned until you confirm.
    case confirmation = 2

    public static func < (a: PopPriority, b: PopPriority) -> Bool { a.rawValue < b.rawValue }
}

public struct ActivePop: Identifiable, Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case message(ChatMessage)
        case confirmation(PendingConfirmation)
        case threadReply(threadId: ThreadID, root: ChatMessage, reply: ThreadReply)
    }

    public let id: String
    public let content: Content
    public let priority: PopPriority

    public init(id: String, content: Content, priority: PopPriority) {
        self.id = id
        self.content = content
        self.priority = priority
    }

    /// Pinned pops (confirmations) never fade on their own.
    public var fades: Bool { priority != .confirmation }
    public var isProtected: Bool { priority > .ambient }

    public var isSystemNote: Bool {
        if case .message(let m) = content { return m.kind == .system }
        return false
    }

    public var senderName: String {
        switch content {
        case .message(let m): return m.senderName
        case .confirmation(let c): return c.message.senderName
        case .threadReply(_, _, let r): return r.senderName
        }
    }

    public var text: String {
        switch content {
        case .message(let m): return m.text
        case .confirmation(let c): return c.message.text
        case .threadReply(_, _, let r): return r.text
        }
    }

    /// What the hover Reply button targets. System notes cannot be replied to.
    public var replyTarget: ReplyTarget? {
        switch content {
        case .message(let m): return m.kind == .system ? nil : .message(m)
        case .confirmation(let c): return .message(c.message)
        case .threadReply(let id, let root, _): return .thread(id: id, root: root)
        }
    }

    // Factories

    public static func forMessage(_ m: ChatMessage, selfId: UserID?) -> ActivePop {
        let mentioned = selfId.map { m.mentions.contains($0) } ?? false
        return ActivePop(id: m.id, content: .message(m), priority: mentioned ? .mention : .ambient)
    }

    public static func forConfirmation(_ c: PendingConfirmation) -> ActivePop {
        ActivePop(id: c.id, content: .confirmation(c), priority: .confirmation)
    }

    public static func forThreadReply(thread: MiniThread, reply: ThreadReply) -> ActivePop {
        ActivePop(id: reply.id, content: .threadReply(threadId: thread.id, root: thread.root, reply: reply), priority: .ambient)
    }
}

/// Enforces "only one pop at a time":
/// - an ambient pop replaces another ambient pop;
/// - an ambient pop is dropped while a mention or confirmation is showing;
/// - mentions and confirmations that arrive while a protected pop is showing
///   wait in a FIFO queue so they are never lost.
public struct PopArbiter: Equatable, Sendable {
    public private(set) var current: ActivePop?
    public private(set) var queue: [ActivePop] = []

    public init() {}

    /// Returns true when the visible pop changed.
    @discardableResult
    public mutating func offer(_ pop: ActivePop) -> Bool {
        if current?.id == pop.id || queue.contains(where: { $0.id == pop.id }) { return false }
        guard let shown = current else {
            current = pop
            return true
        }
        if shown.isProtected {
            if pop.isProtected { queue.append(pop) }
            return false
        }
        current = pop
        return true
    }

    /// Dismiss the visible pop and promote the next queued one. Returns true if anything changed.
    @discardableResult
    public mutating func dismissCurrent() -> Bool {
        guard current != nil else { return false }
        current = queue.isEmpty ? nil : queue.removeFirst()
        return true
    }

    /// Remove a pop wherever it is. Returns true when the visible pop changed.
    @discardableResult
    public mutating func remove(id: String) -> Bool {
        if current?.id == id { return dismissCurrent() }
        queue.removeAll { $0.id == id }
        return false
    }

    /// Drop everything (e.g. leaving a room).
    public mutating func reset() {
        current = nil
        queue.removeAll()
    }

    /// Drop everything that is not a pinned confirmation (used when locking in).
    public mutating func dropUnpinned() -> Bool {
        queue.removeAll { $0.priority != .confirmation }
        if let c = current, c.priority != .confirmation { return dismissCurrent() }
        return false
    }
}

/// Pausable countdown for a pop's fade. Pure value type: callers supply the clock.
public struct FadeTimer: Equatable, Sendable {
    public let duration: TimeInterval
    /// Time left as of `resumedAt` (or frozen while paused).
    public private(set) var remainingAtResume: TimeInterval
    public private(set) var resumedAt: Date?

    public init(duration: TimeInterval, startingAt start: Date) {
        self.duration = duration
        self.remainingAtResume = duration
        self.resumedAt = start
    }

    public var isPaused: Bool { resumedAt == nil }

    public func remaining(at now: Date) -> TimeInterval {
        guard let r = resumedAt else { return remainingAtResume }
        return max(0, remainingAtResume - now.timeIntervalSince(r))
    }

    /// 1 → just appeared, 0 → about to disappear.
    public func progress(at now: Date) -> Double {
        duration > 0 ? remaining(at: now) / duration : 0
    }

    public mutating func pause(at now: Date) {
        guard resumedAt != nil else { return }
        remainingAtResume = remaining(at: now)
        resumedAt = nil
    }

    public mutating func resume(at now: Date) {
        guard resumedAt == nil else { return }
        resumedAt = now
    }
}
