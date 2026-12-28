import Foundation

/// Priority decides whether an incoming pop may replace the one on screen.
public enum PopPriority: Int, Comparable, Sendable {
    /// Normal messages, thread replies and system notes: make way sooner when others are waiting.
    case ambient = 0
    /// A message that @mentions you: always gets its full time on screen.
    case mention = 1
    /// A pending confirmation: pinned until you confirm.
    case confirmation = 2

    public static func < (a: PopPriority, b: PopPriority) -> Bool { a.rawValue < b.rawValue }
}

public struct ActivePop: Identifiable, Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case message(ChatMessage)
        case confirmation(PendingConfirmation)
        /// A message plus its replies, shown as one growing conversation.
        case thread(MiniThread)
    }

    public let id: String
    public let content: Content
    public let priority: PopPriority
    /// The thread a confirmation was sent in, shown above it for context.
    public let thread: MiniThread?

    public init(id: String, content: Content, priority: PopPriority, thread: MiniThread? = nil) {
        self.id = id
        self.content = content
        self.priority = priority
        self.thread = thread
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
        case .thread(let t): return t.replies.last?.senderName ?? t.root.senderName
        }
    }

    public var text: String {
        switch content {
        case .message(let m): return m.text
        case .confirmation(let c): return c.message.text
        case .thread(let t): return t.replies.last?.text ?? t.root.text
        }
    }

    /// What the hover Reply button targets. System notes cannot be replied to.
    public var replyTarget: ReplyTarget? {
        switch content {
        case .message(let m): return m.kind == .system ? nil : .message(m)
        case .confirmation(let c): return thread.map { .thread(id: $0.id, root: $0.root) } ?? .message(c.message)
        case .thread(let t): return .thread(id: t.id, root: t.root)
        }
    }

    /// One row of the conversation shown in the card.
    public struct Line: Identifiable, Equatable, Sendable {
        public let id: String
        public let senderId: UserID
        public let senderName: String
        public let text: String
    }

    /// The conversation, oldest first.
    public var lines: [Line] {
        func line(_ m: ChatMessage) -> Line { Line(id: m.id, senderId: m.senderId, senderName: m.senderName, text: m.text) }
        func line(_ r: ThreadReply) -> Line { Line(id: r.id, senderId: r.senderId, senderName: r.senderName, text: r.text) }
        switch content {
        case .message(let m): return [line(m)]
        case .confirmation(let c):
            let earlier = thread.map { t in [line(t.root)] + t.replies.prefix { $0.id != c.id }.map(line) } ?? []
            return earlier + [line(c.message)]
        case .thread(let t): return [line(t.root)] + t.replies.map(line)
        }
    }

    /// A conversation shares its root message's id, so a reply grows the card
    /// already on screen. Confirmations keep their own pinned card.
    static func conversationId(root: ChatMessage) -> String {
        root.kind == .confirmation ? "thread:" + root.id : root.id
    }

    // Factories

    public static func forMessage(_ m: ChatMessage, selfId: UserID?) -> ActivePop {
        let mentioned = selfId.map { m.mentions.contains($0) } ?? false
        return ActivePop(id: m.id, content: .message(m), priority: mentioned ? .mention : .ambient)
    }

    public static func forConfirmation(_ c: PendingConfirmation, thread: MiniThread? = nil) -> ActivePop {
        ActivePop(id: c.id, content: .confirmation(c), priority: .confirmation, thread: thread)
    }

    public static func forThread(_ thread: MiniThread) -> ActivePop {
        ActivePop(id: conversationId(root: thread.root), content: .thread(thread), priority: .ambient)
    }
}

/// Enforces "only one pop at a time". Whatever arrives while a pop is showing
/// waits its turn, so nobody's message is swapped away before it can be read:
/// - mentions and confirmations go ahead of normal messages, otherwise first come, first served;
/// - only the newest `maxWaitingMessages` normal messages wait (mentions and confirmations are never dropped).
/// `RoomSession` decides how long the visible pop stays.
public struct PopArbiter: Equatable, Sendable {
    public private(set) var current: ActivePop?
    public private(set) var queue: [ActivePop] = []

    public init() {}

    /// Returns true when the visible pop changed.
    @discardableResult
    public mutating func offer(_ pop: ActivePop) -> Bool {
        if contains(id: pop.id) { return update(pop) }
        guard current != nil else {
            current = pop
            return true
        }
        guard !pop.isProtected else {
            queue.insert(pop, at: queue.firstIndex { !$0.isProtected } ?? queue.endIndex)
            return false
        }
        queue.append(pop)
        if queue.filter({ !$0.isProtected }).count > AppConstants.maxWaitingMessages,
           let oldest = queue.firstIndex(where: { !$0.isProtected }) {
            queue.remove(at: oldest)
        }
        return false
    }

    public func contains(id: String) -> Bool {
        current?.id == id || queue.contains { $0.id == id }
    }

    /// Replace the content of a pop that is already showing or queued, keeping
    /// its place and priority. Returns true when the visible pop changed.
    @discardableResult
    public mutating func update(_ pop: ActivePop) -> Bool {
        if let shown = current, shown.id == pop.id {
            guard shown.content != pop.content || shown.thread != pop.thread else { return false }
            current = ActivePop(id: pop.id, content: pop.content, priority: max(shown.priority, pop.priority), thread: pop.thread)
            return true
        }
        if let i = queue.firstIndex(where: { $0.id == pop.id }) {
            queue[i] = ActivePop(id: pop.id, content: pop.content, priority: max(queue[i].priority, pop.priority), thread: pop.thread)
        }
        return false
    }

    /// Swap the visible pop for another one in its place, whatever their priorities.
    public mutating func replaceCurrent(with pop: ActivePop) {
        queue.removeAll { $0.id == pop.id }
        current = pop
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
