import AppKit
import SwiftUI

/// Plain-text input summoned by the global hotkey. It looks like the message it
/// is about to become: a "You" line in the same card messages arrive in. Long messages wrap onto new
/// lines and the bar grows downward, so the whole message stays visible.
/// Enter sends · Tab toggles Confirmation · ⌘Enter sends as Confirmation · Esc cancels (keys handled by OverlayController).
struct InputBarView: View {
    @Environment(\.walkieTheme) private var theme
    let controller: OverlayController
    /// Replying to the message on screen: this is the next line of its card, not a card of its own.
    var isJoined = false
    @FocusState private var focused: Bool

    var body: some View {
        let model = controller.ui.input
        let session = controller.session
        let isNearLimit = model.remainingChars <= AppConstants.charCounterThreshold

        VStack(alignment: .leading, spacing: theme.metrics.rowSpacing) {
            // Only needed when the message itself is not on screen right above.
            if let target = model.replyTarget, session.activePop?.replyTarget?.root.id != target.root.id {
                ConversationLine(name: target.root.senderName, isSelf: target.root.senderId == session.selfId,
                                 text: target.root.text)
                    .lineLimit(1)
            }

            HStack(alignment: .top, spacing: theme.metrics.rowSpacing) {
                Text("You")
                    .font(theme.typography.bodyEmphasis)
                    .foregroundStyle(theme.colors.textSecondary)
                TextField(model.replyTarget == nil ? "Message the room…" : "Reply…",
                          text: Binding(get: { model.text }, set: { model.setText($0); syncField(to: model.text) }),
                          axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .font(theme.typography.body)
                    .foregroundStyle(theme.colors.textPrimary)
                    .tint(theme.colors.accent)
                    .focused($focused)
                    .frame(maxWidth: .infinity, alignment: .leading)

                IconButton(systemName: model.requiresConfirmation ? "checkmark.circle.fill" : "checkmark.circle",
                           help: "Ask for confirmation (Tab)",
                           tint: model.requiresConfirmation ? theme.colors.confirm : theme.colors.textTertiary,
                           font: theme.typography.title) {
                    model.toggleConfirmation()
                }
                // Centers it on the first line without making the line taller than in a message.
                .padding(.vertical, min(0, (lineHeight - theme.metrics.iconButtonSize) / 2))
            }

            if model.hasSuggestions {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(model.suggestions.enumerated()), id: \.element.id) { index, member in
                        SuggestionRow(member: member, selected: index == model.selectedSuggestion) {
                            model.acceptSuggestion(member)
                        }
                    }
                }
            }

            // On its own line, so the text never re-wraps when the counter appears.
            if model.feedback != nil || isNearLimit {
                HStack(alignment: .firstTextBaseline, spacing: theme.metrics.rowSpacing) {
                    Text(model.feedback ?? "")
                        .font(theme.typography.caption)
                        .foregroundStyle(theme.colors.textTertiary)
                    Spacer(minLength: 0)
                    if isNearLimit {
                        Text("\(model.remainingChars)")
                            .font(theme.typography.monoCaption)
                            .foregroundStyle(model.remainingChars <= 10 ? theme.colors.danger : theme.colors.textTertiary)
                    }
                }
            }
        }
        .padding([.bottom, .horizontal], theme.metrics.cardPadding)
        .padding(.top, isJoined ? 0 : theme.metrics.cardPadding)
        .frame(width: theme.metrics.cardWidth, alignment: .leading)
        .walkieCard(isVisible: !isJoined)
        .overlayRegion(.input)
        .onAppear { focused = true }
        .onChange(of: model.focusRequest) { _, _ in focused = true }
    }

    private var lineHeight: CGFloat {
        NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: theme.typography.bodySize)).rounded(.up)
    }

    /// When the cap rejects a keystroke the model does not change, so SwiftUI does
    /// not refresh the field and it would keep showing text that never gets sent.
    private func syncField(to text: String) {
        DispatchQueue.main.async {
            guard controller.ui.input.text == text,
                  let editor = controller.inputEditor, !editor.hasMarkedText(), editor.string != text else { return }
            let excess = (editor.string as NSString).length - (text as NSString).length
            let caret = max(0, editor.selectedRange().location - max(0, excess))
            editor.string = text
            editor.setSelectedRange(NSRange(location: min(caret, (text as NSString).length), length: 0))
            editor.didChangeText()
        }
    }
}

private struct SuggestionRow: View {
    @Environment(\.walkieTheme) private var theme
    let member: Member
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: theme.metrics.rowSpacing) {
                Circle()
                    .fill(theme.avatarColor(for: member.userId))
                    .frame(width: theme.metrics.avatarSize * 0.5, height: theme.metrics.avatarSize * 0.5)
                Text(member.displayName).font(theme.typography.caption).foregroundStyle(theme.colors.textPrimary)
                Text("@" + member.mentionHandle).font(theme.typography.caption).foregroundStyle(theme.colors.textTertiary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, theme.metrics.rowSpacing)
            .frame(height: theme.metrics.suggestionRowHeight)
            .background(
                RoundedRectangle(cornerRadius: theme.metrics.controlCornerRadius, style: .continuous)
                    .fill(selected ? theme.colors.controlFillHover : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
