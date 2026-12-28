import Foundation
import Observation

/// View-only state for the overlay (what is open, what is hovered).
@MainActor
@Observable
public final class OverlayUIState {
    public var corner: ScreenCorner
    public var isHistoryOpen = false
    public var isInputVisible = false
    /// The message you just sent, while it flies off and leaves "Sent" behind.
    public var sentNote: SentNote?
    public var hoveredRegion: OverlayRegion?
    public var isDragging = false
    public var isLockedIn: Bool
    public let input = InputBarModel()

    public init(corner: ScreenCorner, isLockedIn: Bool) {
        self.corner = corner
        self.isLockedIn = isLockedIn
    }
}

public struct SentNote: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let text: String
    /// Why the message did not reach the room; nil when it did.
    public let failure: String?

    public init(text: String, failure: String? = nil) {
        self.text = text
        self.failure = failure
    }
}

/// The input bar: text (wraps, but never contains line breaks), @mention autocomplete, reply target.
@MainActor
@Observable
public final class InputBarModel {
    public private(set) var text = ""
    public var maxChars = AppConstants.defaultMaxMessageChars
    public var requiresConfirmation = false
    public private(set) var replyTarget: ReplyTarget?
    public private(set) var suggestions: [Member] = []
    public private(set) var selectedSuggestion = 0
    public var feedback: String?
    /// Bumped to ask the text field to take focus.
    public private(set) var focusRequest = 0

    @ObservationIgnored private var members: [Member] = []

    public init() {}

    public var remainingChars: Int { maxChars - text.count }
    public var hasSuggestions: Bool { !suggestions.isEmpty }

    public func prepare(reply: ReplyTarget?, maxChars: Int, members: [Member]) {
        if reply != replyTarget {
            text = ""
            requiresConfirmation = false
        }
        replyTarget = reply
        self.maxChars = maxChars
        self.members = members
        feedback = nil
        refreshSuggestions()
        focusRequest += 1
    }

    /// Enforces the character cap as you type (the server enforces it again).
    public func setText(_ newValue: String) {
        text = Self.capped(newValue.replacingOccurrences(of: "\n", with: " "), replacing: text, max: maxChars)
        feedback = nil
        refreshSuggestions()
    }

    /// Fits an edit under the cap. Text added to a message is trimmed to the room
    /// left, so typing in the middle never pushes the end of the message off.
    static func capped(_ new: String, replacing old: String, max: Int) -> String {
        guard new.count > max else { return new }
        let prefix = new.commonPrefix(with: old)
        let tail = old.dropFirst(prefix.count)
        guard old.count <= max, new.dropFirst(prefix.count).hasSuffix(tail) else { return String(new.prefix(max)) }
        let added = new.dropFirst(prefix.count).dropLast(tail.count)
        return prefix + added.prefix(max - old.count) + tail
    }

    public func toggleConfirmation() { requiresConfirmation.toggle() }

    public func moveSelection(_ delta: Int) {
        guard !suggestions.isEmpty else { return }
        selectedSuggestion = (selectedSuggestion + delta + suggestions.count) % suggestions.count
    }

    public func acceptSuggestion(_ member: Member? = nil) {
        guard let chosen = member ?? suggestions[safe: selectedSuggestion] else { return }
        setText(MentionParser.complete(text, with: chosen))
        focusRequest += 1
    }

    public func reset() {
        text = ""
        replyTarget = nil
        requiresConfirmation = false
        suggestions = []
        selectedSuggestion = 0
        feedback = nil
    }

    private func refreshSuggestions() {
        if let query = MentionParser.activeQuery(in: text) {
            suggestions = MentionParser.suggestions(for: query, among: members)
            selectedSuggestion = min(selectedSuggestion, max(0, suggestions.count - 1))
        } else {
            suggestions = []
            selectedSuggestion = 0
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
