import Foundation

/// Client-side defaults. The relay is authoritative for limits and sends its
/// values in `room_joined`; these are used until then and as fallbacks.
public enum AppConstants {
    /// Default per-message character cap (mirrors the server's MAX_MESSAGE_CHARS).
    public static let defaultMaxMessageChars = 140
    /// How long a normal pop, or a confirmation you just confirmed, stays before fading out.
    public static let defaultFadeDuration: TimeInterval = 6
    /// How long a normal pop stays when others are waiting behind it.
    public static let minimumPopTime: TimeInterval = 2
    /// Normal messages that can wait for their turn on screen; beyond this the oldest is dropped.
    public static let maxWaitingMessages = 10
    /// The summon key does not confirm a card this new: you were probably pressing it for something else.
    public static let confirmGuardTime: TimeInterval = 0.5
    /// How long a "Not sent" note stays.
    public static let failedNoteDuration: TimeInterval = 5
    /// How long the "Sent" note stays after you send, including the message flying off.
    public static let sentNoteDuration: TimeInterval = 1.2
    /// Most recent conversation lines shown in a pop; History has the rest.
    public static let maxPopLines = 4
    /// The input bar's character counter appears at this many characters left.
    public static let charCounterThreshold = 20
    /// How long the "Thread closed — Undo" bar stays before the close is committed.
    public static let threadUndoWindow: TimeInterval = 3
    /// Inactivity before a teammate is shown dimmed.
    public static let defaultIdleTimeout: TimeInterval = 5 * 60
    /// How often system idle time is sampled.
    public static let idlePollInterval: TimeInterval = 20
    /// Heartbeat cadence for the WebSocket transport.
    public static let heartbeatInterval: TimeInterval = 20
    /// Default relay endpoint for local development.
    public static let defaultServerURL = "ws://localhost:8787/ws"
    /// Teammate circles shown before collapsing into a `+N` overflow circle.
    public static let maxVisibleAvatars = 4
    /// Number of most-recently-active teammates shown when collapsed.
    public static let collapsedVisibleAvatars = 3
}
