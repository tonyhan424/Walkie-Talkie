import AppKit
import SwiftUI

/// Plain-text input summoned by the global hotkey. Long messages wrap onto new
/// lines and the bar grows downward, so the whole message stays visible.
/// Enter sends · Tab toggles Confirmation · ⌘Enter sends as Confirmation · Esc cancels (keys handled by OverlayController).
struct InputBarView: View {
    @Environment(\.walkieTheme) private var theme
    let controller: OverlayController
    @FocusState private var focused: Bool

    var body: some View {
        let model = controller.ui.input
        let session = controller.session
        let isReply = model.replyTarget != nil
        let rowHeight = theme.metrics.iconButtonSize

        VStack(alignment: .leading, spacing: theme.metrics.rowSpacing) {
            // Only needed when the message itself is not on screen right above.
            if let target = model.replyTarget, session.activePop?.replyTarget?.root.id != target.root.id {
                HStack(spacing: theme.metrics.rowSpacing / 2) {
                    Image(systemName: "arrowshape.turn.up.left")
                    Text("\(target.root.senderName): \(target.root.text)").lineLimit(1)
                }
                .font(theme.typography.caption)
                .foregroundStyle(theme.colors.textTertiary)
            }

            HStack(alignment: .top, spacing: theme.metrics.rowSpacing) {
                TextField("Say something to the room…",
                          text: Binding(get: { model.text }, set: { model.setText($0); syncField(to: model.text) }),
                          axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .font(theme.typography.body)
                    .foregroundStyle(theme.colors.textPrimary)
                    .tint(theme.colors.accent)
                    .focused($focused)
                    // Lines the first line up with the controls. Fixed, so extra lines only add height below.
                    .padding(.vertical, max(0, (rowHeight - lineHeight) / 2))
                    .frame(maxWidth: .infinity, alignment: .leading)

                if !isReply {
                    IconButton(systemName: model.requiresConfirmation ? "checkmark.circle.fill" : "checkmark.circle",
                               help: "Ask for confirmation (Tab)",
                               tint: model.requiresConfirmation ? theme.colors.confirm : theme.colors.textTertiary,
                               font: theme.typography.title) {
                        model.toggleConfirmation()
                    }
                }
                // One fixed slot for both, so the text never re-wraps when the counter appears.
                Group {
                    if model.remainingChars <= AppConstants.charCounterThreshold {
                        Text("\(model.remainingChars)")
                            .font(theme.typography.monoCaption)
                            .foregroundStyle(model.remainingChars <= 10 ? theme.colors.danger : theme.colors.textTertiary)
                            .fixedSize()
                    } else {
                        CooldownRing(session: session)
                    }
                }
                .frame(width: rowHeight, height: rowHeight)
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
        .walkieCard(highlighted: true)
        .background {
            RoundedRectangle(cornerRadius: theme.metrics.cardCornerRadius + theme.metrics.focusGlowWidth, style: .continuous)
                .fill(theme.colors.focusGlow)
                .padding(-theme.metrics.focusGlowWidth)
        }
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
