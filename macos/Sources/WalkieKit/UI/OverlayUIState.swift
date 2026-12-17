import Foundation
import Observation

/// View-only state for the overlay (what is open, what is hovered).
@MainActor
@Observable
public final class OverlayUIState {
    public var corner: ScreenCorner
    public var isHistoryOpen = false
    public var isInputVisible = false
    public var hoveredRegion: OverlayRegion?
    public var isDragging = false
    public var isLockedIn: Bool
    public let input = InputBarModel()

    public init(corner: ScreenCorner, isLockedIn: Bool) {
        self.corner = corner
        self.isLockedIn = isLockedIn
    }
}

/// The single-line input bar: text, @mention autocomplete, reply target.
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
        if reply != replyTarget { text = "" }
        replyTarget = reply
        self.maxChars = maxChars
        self.members = members
        feedback = nil
        if reply != nil { requiresConfirmation = false }
        refreshSuggestions()
        focusRequest += 1
    }

    /// Enforces the character cap as you type (the server enforces it again).
    public func setText(_ newValue: String) {
        let singleLine = newValue.replacingOccurrences(of: "\n", with: " ")
        text = String(singleLine.prefix(maxChars))
        feedback = nil
        refreshSuggestions()
    }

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
