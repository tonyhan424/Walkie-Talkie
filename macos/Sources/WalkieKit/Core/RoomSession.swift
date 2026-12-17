import Foundation
import Observation

public enum ConnectionStatus: Equatable, Sendable {
    case offline
    case connecting
    case online
    case reconnecting(retryIn: TimeInterval?)
}

public enum SendOutcome: Equatable, Sendable {
    case sent
    case empty
    case tooLong(limit: Int)
    case coolingDown(remaining: TimeInterval)
    case notInRoom
}

public struct PendingThreadClose: Equatable, Sendable {
    public let threadId: ThreadID
    public let startedAt: Date
    public let deadline: Date
}

/// The messaging engine: room state, pop arbitration, cooldown and the
/// close-with-undo flow. It only speaks `RoomTransport` and `AuthProvider`,
/// and knows nothing about AppKit or SwiftUI.
@MainActor
@Observable
public final class RoomSession {
    // MARK: Observable state

    public private(set) var status: ConnectionStatus = .offline
    public private(set) var room: RoomInfo?
    public private(set) var selfMember: Member?
    /// Everyone in the room, including you, in join order.
    public private(set) var members: [Member] = []
    public private(set) var limits: RoomLimits = .defaults
    public private(set) var confirmations: [PendingConfirmation] = []
    public private(set) var threads: [MiniThread] = []
    public private(set) var pendingClose: PendingThreadClose?
    public private(set) var cooldownUntil: Date = .distantPast
    public private(set) var lastError: String?
    public private(set) var isJoining = false
    public private(set) var pops = PopArbiter()
    public private(set) var fade: FadeTimer?

    /// Locked in: no pops are shown; state keeps updating in the background.
    public var isSuppressed = false {
        didSet {
            guard isSuppressed != oldValue, isSuppressed else { return }
            if pops.dropUnpinned() { popChanged() }
        }
    }

    // MARK: Dependencies

    @ObservationIgnored private let transport: RoomTransport
    @ObservationIgnored private let auth: AuthProvider
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let undoWindow: TimeInterval
    @ObservationIgnored public var fadeDuration: () -> TimeInterval
    /// Called when someone @mentions you (the app plays a quiet tick if enabled).
    @ObservationIgnored public var onMention: (() -> Void)?

    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    @ObservationIgnored private var undoTask: Task<Void, Never>?
    @ObservationIgnored private var joinIntent: JoinIntent?
    /// Local clock minus server clock, applied to server deadlines (cooldowns).
    @ObservationIgnored private var clockOffset: TimeInterval = 0
    @ObservationIgnored private var isPopHovered = false
    @ObservationIgnored private var localPresence: Presence = .active

    private struct JoinIntent {
        var code: String?
        var create: Bool
        var displayName: String
    }

    public init(transport: RoomTransport,
                auth: AuthProvider,
                fadeDuration: @escaping () -> TimeInterval = { AppConstants.defaultFadeDuration },
                undoWindow: TimeInterval = AppConstants.threadUndoWindow,
                now: @escaping () -> Date = Date.init) {
        self.transport = transport
        self.auth = auth
        self.fadeDuration = fadeDuration
        self.undoWindow = undoWindow
        self.now = now
        transport.onEvent = { [weak self] event in self?.handle(event) }
    }

    // MARK: Derived state

    public var selfId: UserID? { selfMember?.userId }
    public var teammates: [Member] { members.filter { $0.userId != selfId } }
    public var activePop: ActivePop? { isSuppressed ? nil : pops.current }

    /// Threads to list in the History window (a thread being closed is hidden locally).
    public var visibleThreads: [MiniThread] { threads.filter { $0.id != pendingClose?.threadId } }

    public func member(_ id: UserID) -> Member? { members.first { $0.userId == id } }

    public func confirmation(_ id: MessageID) -> PendingConfirmation? { confirmations.first { $0.id == id } }

    public func cooldownRemaining(at date: Date? = nil) -> TimeInterval {
        max(0, cooldownUntil.timeIntervalSince(date ?? now()))
    }

    /// Fraction of the cooldown left (1 → just sent, 0 → ready).
    public func cooldownProgress(at date: Date? = nil) -> Double {
        let total = limits.sendCooldown
        return total > 0 ? min(1, cooldownRemaining(at: date) / total) : 0
    }

    public func popProgress(at date: Date) -> Double { fade?.progress(at: date) ?? 1 }

    /// Teammates for the icon cluster: everyone when ≤ 4, otherwise the 3 most
    /// recently active plus an overflow count.
    public func clusterTeammates(maxVisible: Int = AppConstants.maxVisibleAvatars,
                                 collapsedCount: Int = AppConstants.collapsedVisibleAvatars) -> (visible: [Member], overflow: Int) {
        let others = teammates
        guard others.count > maxVisible else { return (others, 0) }
        let recent = others.sorted { $0.lastActiveAt > $1.lastActiveAt }.prefix(collapsedCount)
        return (Array(recent), others.count - recent.count)
    }

    // MARK: Room lifecycle

    public func connect() { transport.connect() }

    public func join(code: String, displayName: String) {
        startJoin(JoinIntent(code: code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), create: false, displayName: displayName))
    }

    public func createRoom(displayName: String) {
        startJoin(JoinIntent(code: nil, create: true, displayName: displayName))
    }

    public func leave() {
        transport.send(.leaveRoom)
        joinIntent = nil
        resetRoomState()
    }

    private func startJoin(_ intent: JoinIntent) {
        let name = intent.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { lastError = "Enter a display name"; return }
        if !intent.create && (intent.code ?? "").isEmpty { lastError = "Enter a room code"; return }
        lastError = nil
        var i = intent
        i.displayName = name
        joinIntent = i
        isJoining = true
        transport.connect()
        if transport.state == .connected { sendJoin() }
    }

    private func sendJoin() {
        guard let intent = joinIntent else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let creds = try await self.auth.credentials(displayName: intent.displayName)
                self.transport.send(.joinRoom(code: intent.code, create: intent.create, auth: creds))
            } catch {
                self.isJoining = false
                self.lastError = "Sign-in failed: \(error.localizedDescription)"
            }
        }
    }

    // MARK: Messaging

    /// Broadcast to the room, or reply when `replyTo` is set.
    @discardableResult
    public func send(_ rawText: String, requiresConfirmation: Bool = false, replyTo: ReplyTarget? = nil) -> SendOutcome {
        guard room != nil, status == .online else { return .notInRoom }
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .empty }
        guard text.count <= limits.maxMessageChars else { return .tooLong(limit: limits.maxMessageChars) }
        let remaining = cooldownRemaining()
        guard remaining <= 0 else { return .coolingDown(remaining: remaining) }

        let clientId = UUID().uuidString
        switch replyTo {
        case nil:
            let mentions = MentionParser.resolve(text, members: teammates)
            transport.send(.sendMessage(clientMessageId: clientId, text: text,
                                        requiresConfirmation: requiresConfirmation, mentions: mentions))
        case .message(let m)?:
            transport.send(.replyThread(clientMessageId: clientId, threadId: nil, messageId: m.id, text: text))
        case .thread(let id, _)?:
            transport.send(.replyThread(clientMessageId: clientId, threadId: id, messageId: nil, text: text))
        }
        // Optimistic cooldown; the server's ack (or cooldown error) corrects it.
        cooldownUntil = now().addingTimeInterval(limits.sendCooldown)
        if let id = selfId { touch(id) }
        return .sent
    }

    public func confirm(_ messageId: MessageID) {
        guard let selfId, let index = confirmations.firstIndex(where: { $0.id == messageId }) else { return }
        guard confirmations[index].awaitsConfirmation(from: selfId) else { return }
        confirmations[index].confirmedUserIds.append(selfId)
        transport.send(.confirmMessage(messageId: messageId))
        if pops.remove(id: messageId) { popChanged() }
    }

    // MARK: Pops

    public func setPopHovered(_ hovered: Bool) {
        guard hovered != isPopHovered else { return }
        isPopHovered = hovered
        guard var timer = fade else { return }
        if hovered {
            timer.pause(at: now())
            fade = timer
            fadeTask?.cancel()
        } else {
            timer.resume(at: now())
            fade = timer
            scheduleFade()
        }
    }

    public func dismissActivePop() {
        if pops.dismissCurrent() { popChanged() }
    }

    private func offer(_ pop: ActivePop) {
        if isSuppressed && pop.priority != .confirmation { return }
        if pop.priority == .mention { onMention?() }
        if pops.offer(pop) { popChanged() }
    }

    private func popChanged() {
        fadeTask?.cancel()
        guard let pop = pops.current, pop.fades else {
            fade = nil
            return
        }
        var timer = FadeTimer(duration: fadeDuration(), startingAt: now())
        if isPopHovered { timer.pause(at: now()) }
        fade = timer
        if !isPopHovered { scheduleFade() }
    }

    private func scheduleFade() {
        fadeTask?.cancel()
        guard let timer = fade, let popId = pops.current?.id else { return }
        let remaining = timer.remaining(at: now())
        fadeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled, let self, self.pops.current?.id == popId else { return }
            self.dismissActivePop()
        }
    }

    // MARK: Threads

    /// Hide the thread locally and start the undo window; the close is committed afterwards.
    public func closeThread(_ threadId: ThreadID) {
        if let pending = pendingClose, pending.threadId != threadId { commitClose(pending.threadId) }
        let start = now()
        pendingClose = PendingThreadClose(threadId: threadId, startedAt: start, deadline: start.addingTimeInterval(undoWindow))
        undoTask?.cancel()
        undoTask = Task { [weak self, undoWindow] in
            try? await Task.sleep(for: .seconds(undoWindow))
            guard !Task.isCancelled, let self, self.pendingClose?.threadId == threadId else { return }
            self.commitClose(threadId)
        }
    }

    public func undoCloseThread() {
        undoTask?.cancel()
        undoTask = nil
        pendingClose = nil
    }

    private func commitClose(_ threadId: ThreadID) {
        if pendingClose?.threadId == threadId {
            undoTask?.cancel()
            pendingClose = nil
        }
        threads.removeAll { $0.id == threadId }
        transport.send(.closeThread(threadId: threadId))
    }

    // MARK: Presence

    public func updateLocalPresence(_ presence: Presence) {
        localPresence = presence
        guard room != nil else { return }
        transport.send(.presenceUpdate(presence))
        if let id = selfId, let i = members.firstIndex(where: { $0.userId == id }) {
            members[i].presence = presence
            if presence == .active { members[i].lastActiveAt = now() }
        }
    }

    private func touch(_ userId: UserID) {
        guard let i = members.firstIndex(where: { $0.userId == userId }) else { return }
        members[i].lastActiveAt = now()
        members[i].presence = .active
    }

    // MARK: Transport events

    func handle(_ event: TransportEvent) {
        switch event {
        case .stateChanged(let state):
            switch state {
            case .idle: status = .offline
            case .connecting: status = status == .offline ? .connecting : status
            case .connected:
                status = .online
                if joinIntent != nil { sendJoin() } // first join, or rejoin after a drop
            case .disconnected(_, let retry):
                status = .reconnecting(retryIn: retry)
            }
        case .received(let e):
            handle(e)
        }
    }

    func handle(_ event: ServerEvent) {
        switch event {
        case .roomJoined(let snap):
            apply(snap)
        case .memberJoined(let m):
            if let i = members.firstIndex(where: { $0.userId == m.userId }) { members[i] = m } else { members.append(m) }
        case .memberLeft(let id):
            members.removeAll { $0.userId == id }
        case .presenceUpdate(let p):
            if let i = members.firstIndex(where: { $0.userId == p.userId }) {
                members[i].presence = p.presence
                members[i].lastActiveAt = p.lastActiveAt
            }
        case .message(let m):
            receive(m)
        case .sendAck(let ack):
            cooldownUntil = ack.cooldownUntil.addingTimeInterval(clockOffset)
            if let m = ack.message, m.kind == .confirmation, confirmation(m.id) == nil {
                let expected = teammates.map(\.userId)
                confirmations.append(PendingConfirmation(message: m, expectedUserIds: expected, createdAt: m.sentAt))
            }
        case .confirmationUpdated(let change):
            upsert(change.confirmation)
        case .confirmationResolved(let id):
            confirmations.removeAll { $0.id == id }
            if pops.remove(id: id) { popChanged() }
        case .threadUpdated(let change):
            upsert(change.thread)
            if let reply = change.reply, reply.senderId != selfId, change.thread.id != pendingClose?.threadId {
                offer(.forThreadReply(thread: change.thread, reply: reply))
            }
        case .threadClosed(let threadId, _):
            threads.removeAll { $0.id == threadId }
            if pendingClose?.threadId == threadId { undoCloseThread() }
            for pop in [pops.current].compactMap({ $0 }) + pops.queue {
                if case .threadReply(let id, _, _) = pop.content, id == threadId, pops.remove(id: pop.id) { popChanged() }
            }
        case .heartbeatAck, .unknown:
            break
        case .error(let err):
            handle(err)
        }
    }

    private func apply(_ snap: RoomSnapshot) {
        clockOffset = now().timeIntervalSince(snap.serverTime)
        let isNewRoom = room?.roomId != snap.room.roomId
        room = snap.room
        selfMember = snap.selfMember
        members = snap.members
        limits = snap.limits
        confirmations = snap.confirmations
        threads = snap.threads
        cooldownUntil = snap.cooldownUntil.addingTimeInterval(clockOffset)
        isJoining = false
        lastError = nil
        // Reconnects should rejoin the same room rather than create another.
        joinIntent?.code = snap.room.roomCode
        joinIntent?.create = false
        if isNewRoom { pops.reset(); popChanged() }
        for c in snap.confirmations where c.awaitsConfirmation(from: snap.selfMember.userId) {
            offer(.forConfirmation(c))
        }
        if localPresence == .idle { transport.send(.presenceUpdate(.idle)) }
    }

    private func receive(_ m: ChatMessage) {
        touch(m.senderId)
        switch m.kind {
        case .confirmation:
            let c = PendingConfirmation(message: m, expectedUserIds: teammates.map(\.userId).filter { $0 != m.senderId } + [selfId].compactMap { $0 }, createdAt: m.sentAt)
            if confirmation(m.id) == nil { confirmations.append(c) }
            if m.senderId != selfId {
                if let selfId, m.mentions.contains(selfId) { onMention?() }
                offer(.forConfirmation(confirmation(m.id) ?? c))
            }
        case .normal, .system, .threadReply:
            guard m.senderId != selfId || m.kind == .system else { return }
            offer(.forMessage(m, selfId: selfId))
        }
    }

    private func upsert(_ c: PendingConfirmation) {
        if let i = confirmations.firstIndex(where: { $0.id == c.id }) { confirmations[i] = c } else { confirmations.append(c) }
        if let selfId, c.hasConfirmed(selfId), pops.remove(id: c.id) { popChanged() }
    }

    private func upsert(_ t: MiniThread) {
        if let i = threads.firstIndex(where: { $0.id == t.id }) { threads[i] = t } else { threads.append(t) }
    }

    private func handle(_ err: ServerError) {
        switch err.code {
        case "cooldown":
            if let ms = err.retryAfterMs { cooldownUntil = now().addingTimeInterval(TimeInterval(ms) / 1000) }
        case "room_not_found", "room_full", "auth_failed":
            isJoining = false
            joinIntent = nil
            if room != nil { resetRoomState() }
        case "not_in_room":
            // Server lost our membership (e.g. relay restarted): rejoin if we can.
            if joinIntent != nil { sendJoin() }
        default:
            break
        }
        lastError = err.message
    }

    private func resetRoomState() {
        room = nil
        selfMember = nil
        members = []
        confirmations = []
        threads = []
        undoCloseThread()
        pops.reset()
        popChanged()
        isJoining = false
    }

    /// Clears the last error banner.
    public func clearError() { lastError = nil }
}
