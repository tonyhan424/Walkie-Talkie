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

/// What the summon hotkey does right now.
public enum SummonAction: Equatable, Sendable {
    /// A confirmation is pinned: confirm it.
    case confirm(MessageID)
    /// A message is showing: reply to it.
    case reply(ReplyTarget)
    /// Nothing to answer: write a new message.
    case compose
    /// The card is showing "Confirmed" on its way out: ignore a repeated press.
    case ignore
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
    /// The confirmation you just confirmed, while its card shows "Confirmed".
    public private(set) var confirmedPopId: MessageID?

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
    @ObservationIgnored private let confirmedHold: TimeInterval
    @ObservationIgnored public var fadeDuration: () -> TimeInterval
    /// Called when someone @mentions you (the app plays a quiet tick if enabled).
    @ObservationIgnored public var onMention: (() -> Void)?

    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    @ObservationIgnored private var undoTask: Task<Void, Never>?
    @ObservationIgnored private var confirmedTask: Task<Void, Never>?
    @ObservationIgnored private var joinIntent: JoinIntent?
    /// Local clock minus server clock, applied to server deadlines (cooldowns).
    @ObservationIgnored private var clockOffset: TimeInterval = 0
    @ObservationIgnored private var isPopHovered = false
    /// You are replying to the visible pop: it neither fades nor gets replaced.
    @ObservationIgnored private var isPopHeld = false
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
                confirmedHold: TimeInterval = AppConstants.confirmedPopHold,
                now: @escaping () -> Date = Date.init) {
        self.transport = transport
        self.auth = auth
        self.fadeDuration = fadeDuration
        self.undoWindow = undoWindow
        self.confirmedHold = confirmedHold
        self.now = now
        transport.onEvent = { [weak self] event in self?.handle(event) }
    }

    // MARK: Derived state

    public var selfId: UserID? { selfMember?.userId }
    public var teammates: [Member] { members.filter { $0.userId != selfId } }
    public var activePop: ActivePop? { isSuppressed ? nil : pops.current }

    public var summonAction: SummonAction {
        guard let pop = activePop else { return .compose }
        if case .confirmation(let c) = pop.content {
            return c.id == confirmedPopId ? .ignore : .confirm(c.id)
        }
        return pop.replyTarget.map(SummonAction.reply) ?? .compose
    }

    /// Confirmations still waiting on someone, newest first, for the History window.
    public var pendingConfirmations: [PendingConfirmation] { confirmations.sorted { $0.createdAt > $1.createdAt } }

    /// Threads for the History window, latest activity first (a thread being closed is hidden locally).
    public var visibleThreads: [MiniThread] {
        func lastActivity(_ t: MiniThread) -> Date { t.replies.last?.sentAt ?? t.createdAt }
        return threads.filter { $0.id != pendingClose?.threadId }.sorted { lastActivity($0) > lastActivity($1) }
    }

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
        guard activePop?.id == messageId else {
            if pops.remove(id: messageId) { popChanged() }
            return
        }
        // Show "Confirmed" briefly before the card goes away.
        confirmedPopId = messageId
        confirmedTask = Task { [weak self, confirmedHold] in
            try? await Task.sleep(for: .seconds(confirmedHold))
            guard !Task.isCancelled, let self, self.confirmedPopId == messageId else { return }
            self.confirmedPopId = nil
            self.removeConfirmationPop(messageId)
        }
    }

    private func removeConfirmationPop(_ id: MessageID) {
        guard id != confirmedPopId else { return } // the "Confirmed" timer removes it
        if pops.remove(id: id) { popChanged() }
    }

    // MARK: Pops

    public func setPopHovered(_ hovered: Bool) {
        guard hovered != isPopHovered else { return }
        isPopHovered = hovered
        refreshFade()
    }

    /// Keep the visible pop on screen while you reply to it.
    public func beginReply(to target: ReplyTarget) {
        isPopHeld = activePop?.replyTarget?.root.id == target.root.id
        refreshFade()
    }

    /// `sent` restarts the countdown so there is time to see your own reply land.
    public func endReply(sent: Bool) {
        guard isPopHeld else { return }
        isPopHeld = false
        if sent { popChanged() } else { refreshFade() }
    }

    private var isFadePaused: Bool { isPopHovered || isPopHeld }

    private func refreshFade() {
        guard var timer = fade else { return }
        if isFadePaused {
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
        if pops.offer(pop, holding: isPopHeld || confirmedPopId != nil) { popChanged() }
    }

    private func popChanged() {
        fadeTask?.cancel()
        guard let pop = pops.current, pop.fades else {
            fade = nil
            return
        }
        var timer = FadeTimer(duration: fadeDuration(), startingAt: now())
        if isFadePaused { timer.pause(at: now()) }
        fade = timer
        if !isFadePaused { scheduleFade() }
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
            removeConfirmationPop(id)
        case .threadUpdated(let change):
            upsert(change.thread)
            if let reply = change.reply, change.thread.id != pendingClose?.threadId {
                let pop = ActivePop.forThread(change.thread)
                if reply.senderId != selfId {
                    offer(pop)
                } else if pops.update(pop) { // your own reply only joins a card that is already up
                    popChanged()
                }
            }
        case .threadClosed(let threadId, _):
            threads.removeAll { $0.id == threadId }
            if pendingClose?.threadId == threadId { undoCloseThread() }
            for pop in [pops.current].compactMap({ $0 }) + pops.queue {
                if case .thread(let t) = pop.content, t.id == threadId, pops.remove(id: pop.id) { popChanged() }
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
        if isNewRoom { resetPops() }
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
        if let selfId, c.hasConfirmed(selfId) { removeConfirmationPop(c.id) }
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
        resetPops()
        isJoining = false
    }

    private func resetPops() {
        confirmedTask?.cancel()
        confirmedPopId = nil
        isPopHeld = false
        pops.reset()
        popChanged()
    }

    /// Clears the last error banner.
    public func clearError() { lastError = nil }
}
