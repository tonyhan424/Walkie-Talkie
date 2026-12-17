import SwiftUI

/// Single-line plain-text input summoned by the global hotkey.
/// Enter sends · ⌘Enter sends as Confirmation · Esc cancels (keys handled by OverlayController).
struct InputBarView: View {
    @Environment(\.walkieTheme) private var theme
    let controller: OverlayController
    @FocusState private var focused: Bool

    var body: some View {
        let model = controller.ui.input
        let session = controller.session
        let isReply = model.replyTarget != nil

        VStack(alignment: .leading, spacing: theme.metrics.rowSpacing) {
            if let target = model.replyTarget {
                HStack(spacing: theme.metrics.rowSpacing / 2) {
                    Image(systemName: "arrowshape.turn.up.left")
                    Text("\(target.root.senderName): \(target.root.text)").lineLimit(1)
                }
                .font(theme.typography.caption)
                .foregroundStyle(theme.colors.textTertiary)
            }

            HStack(spacing: theme.metrics.rowSpacing) {
                TextField(isReply ? "Reply…" : "Say something to the room…",
                          text: Binding(get: { model.text }, set: { model.setText($0) }))
                    .textFieldStyle(.plain)
                    .font(theme.typography.body)
                    .foregroundStyle(theme.colors.textPrimary)
                    .focused($focused)

                Text("\(model.remainingChars)")
                    .font(theme.typography.monoCaption)
                    .foregroundStyle(model.remainingChars <= 10 ? theme.colors.danger : theme.colors.textTertiary)

                if !isReply {
                    IconButton(systemName: model.requiresConfirmation ? "checkmark.seal.fill" : "checkmark.seal",
                               help: "Ask for confirmation (⌘↩)",
                               tint: model.requiresConfirmation ? theme.colors.confirm : nil) {
                        model.requiresConfirmation.toggle()
                    }
                }
                CooldownRing(session: session)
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

            if let feedback = model.feedback {
                Text(feedback)
                    .font(theme.typography.caption)
                    .foregroundStyle(theme.colors.textTertiary)
            }
        }
        .padding(theme.metrics.cardPadding)
        .frame(width: theme.metrics.inputWidth, alignment: .leading)
        .walkieCard()
        .overlayRegion(.input)
        .onAppear { focused = true }
        .onChange(of: model.focusRequest) { _, _ in focused = true }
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
