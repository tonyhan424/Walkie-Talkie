import SwiftUI

/// Stands where the input bar was after you send.
struct NoteView: View {
    let note: SentNote

    var body: some View {
        if let reason = note.failure { FailedNoteView(text: note.text, reason: reason) } else { SentNoteView(note: note) }
    }
}

/// Keeps the text on screen so it can be typed again.
private struct FailedNoteView: View {
    @Environment(\.walkieTheme) private var theme
    let text: String
    let reason: String

    var body: some View {
        VStack(alignment: .leading, spacing: theme.metrics.rowSpacing / 2) {
            Text("Not sent. \(reason)")
                .font(theme.typography.captionEmphasis)
                .foregroundStyle(theme.colors.danger)
            Text(text)
                .font(theme.typography.body)
                .foregroundStyle(theme.colors.textPrimary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(theme.metrics.cardPadding)
        .frame(width: theme.metrics.inputWidth, alignment: .leading)
        .walkieCard(highlighted: true)
    }
}

/// Plays when you send: the message flies off to the right and uncovers "Sent".
/// It reports no overlay region, so clicks pass straight through it.
private struct SentNoteView: View {
    @Environment(\.walkieTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let note: SentNote
    @State private var hasFlown = false

    var body: some View {
        // The message sizes the card, so "Sent" sits exactly where the input bar was.
        Text(note.text)
            .font(theme.typography.body)
            .foregroundStyle(theme.colors.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: theme.metrics.iconButtonSize, alignment: .leading)
            .padding(theme.metrics.cardPadding)
            .frame(width: theme.metrics.inputWidth, alignment: .leading)
            .walkieCard(highlighted: true)
            .offset(x: hasFlown && !reduceMotion ? theme.metrics.inputWidth : 0)
            .opacity(hasFlown ? 0 : 1)
            .background {
                HStack(spacing: theme.metrics.rowSpacing / 2) {
                    Image(systemName: "checkmark")
                    Text("Sent")
                }
                .font(theme.typography.bodyEmphasis)
                .foregroundStyle(theme.colors.confirm)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .walkieCard()
                // Fades in underneath: a see-through card would show it too early.
                .opacity(hasFlown ? 1 : 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Sent")
            .onAppear {
                withAnimation(theme.motion.sendFlyAnimation) { hasFlown = true }
            }
    }
}
