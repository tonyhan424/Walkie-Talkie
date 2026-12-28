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
            ConversationLine(isSelf: true, text: text)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(theme.metrics.cardPadding)
        .frame(width: theme.metrics.cardWidth, alignment: .leading)
        .walkieCard()
    }
}

/// Plays when you send: the message shoots off to the right and leaves the word
/// "Sent", which fades at once. It reports no overlay region, so clicks pass
/// straight through it.
private struct SentNoteView: View {
    @Environment(\.walkieTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let note: SentNote
    @State private var hasFlown = false
    @State private var hasFaded = false

    var body: some View {
        // The message sizes the card, so "Sent" sits exactly where the input bar was.
        ConversationLine(isSelf: true, text: note.text)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(theme.metrics.cardPadding)
            .frame(width: theme.metrics.cardWidth, alignment: .leading)
            .walkieCard()
            .offset(x: hasFlown && !reduceMotion ? theme.metrics.cardWidth : 0)
            .opacity(hasFlown ? 0 : 1)
            .background {
                Text("Sent")
                    .font(theme.typography.bodyEmphasis)
                    .foregroundStyle(theme.colors.confirm)
                    // There is no card behind it, so a soft edge keeps it readable on any window.
                    .shadow(color: theme.colors.cardFill, radius: theme.metrics.hairline * 3)
                    .opacity(hasFlown ? 1 : 0)
                    .opacity(hasFaded ? 0 : 1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Sent")
            .onAppear {
                withAnimation(theme.motion.sendFlyAnimation) { hasFlown = true }
                withAnimation(theme.motion.sentFadeAnimation) { hasFaded = true }
            }
    }
}
