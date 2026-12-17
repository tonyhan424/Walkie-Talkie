import SwiftUI

/// The single active pop. Normal pops fade (hover pauses); confirmations stay pinned.
struct MessagePopView: View {
    @Environment(\.walkieTheme) private var theme
    let controller: OverlayController
    let pop: ActivePop

    var body: some View {
        let session = controller.session
        let hovered = controller.ui.hoveredRegion == .pop
        let mentioned = pop.priority == .mention

        VStack(alignment: .leading, spacing: theme.metrics.rowSpacing) {
            HStack(spacing: theme.metrics.rowSpacing) {
                if !pop.isSystemNote {
                    Text(pop.senderName)
                        .font(theme.typography.captionEmphasis)
                        .foregroundStyle(mentioned ? theme.colors.accent : theme.colors.textSecondary)
                }
                if case .threadReply(_, let root, _) = pop.content {
                    Text("in thread · \(root.text)")
                        .font(theme.typography.caption)
                        .foregroundStyle(theme.colors.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            Text(pop.text)
                .font(pop.isSystemNote ? theme.typography.caption.italic() : theme.typography.body)
                .foregroundStyle(pop.isSystemNote ? theme.colors.textSecondary : theme.colors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if case .confirmation(let c) = pop.content {
                HStack(spacing: theme.metrics.rowSpacing) {
                    PillButton(title: "Confirm", systemImage: "checkmark", tint: theme.colors.confirm) {
                        session.confirm(c.id)
                    }
                    if hovered { replyButton }
                    Spacer(minLength: 0)
                }
            } else if hovered, pop.replyTarget != nil {
                HStack { replyButton; Spacer(minLength: 0) }
                    .transition(.opacity)
            }

            if pop.fades {
                PopTimerBar(session: session)
            }
        }
        .padding(theme.metrics.cardPadding)
        .frame(width: theme.metrics.popWidth, alignment: .leading)
        .walkieCard(highlighted: mentioned)
        .overlayRegion(.pop)
        .animation(theme.motion.hoverAnimation, value: hovered)
    }

    private var replyButton: some View {
        PillButton(title: "Reply", systemImage: "arrowshape.turn.up.left") {
            if let target = pop.replyTarget { controller.showInput(reply: target) }
        }
    }
}
