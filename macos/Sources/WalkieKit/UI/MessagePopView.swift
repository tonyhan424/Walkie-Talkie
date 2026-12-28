import SwiftUI

/// The single active pop: one message, or a conversation that grows as people
/// reply. Normal pops fade (hovering or replying pauses them); confirmations stay pinned.
struct MessagePopView: View {
    @Environment(\.walkieTheme) private var theme
    let controller: OverlayController
    let pop: ActivePop
    /// You are replying: the input bar continues this card, which is then drawn around both.
    var isJoined = false

    var body: some View {
        let session = controller.session
        let hovered = controller.ui.hoveredRegion == .pop
        let highlighted = pop.isProtected
        let shape = RoundedRectangle(cornerRadius: theme.metrics.cardCornerRadius, style: .continuous)

        VStack(alignment: .leading, spacing: theme.metrics.rowSpacing) {
            conversation(selfId: session.selfId)

            if case .confirmation(let c) = pop.content {
                HStack(spacing: theme.metrics.rowSpacing) {
                    confirmButton(c)
                    if session.confirmedPopId == c.id {
                        if !controller.ui.isInputVisible {
                            replyButton(title: "\(controller.prefs.summonHotkey.spelledOut) to reply")
                        }
                    } else if hovered, !controller.ui.isInputVisible {
                        replyButton()
                    }
                    Spacer(minLength: 0)
                }
            } else if hovered, !controller.ui.isInputVisible, pop.replyTarget != nil {
                HStack { replyButton(); Spacer(minLength: 0) }
                    .transition(.opacity)
            }
        }
        .padding([.top, .horizontal], theme.metrics.cardPadding)
        .padding(.bottom, isJoined ? theme.metrics.rowSpacing : theme.metrics.cardPadding)
        .frame(width: theme.metrics.cardWidth, alignment: .leading)
        .overlay(alignment: .bottom) {
            if session.fade != nil, !isJoined { PopTimerBar(session: session) }
        }
        .clipShape(shape)
        .walkieCard(highlighted: highlighted, isVisible: !isJoined)
        .overlayRegion(.pop)
        .animation(theme.motion.hoverAnimation, value: session.confirmedPopId)
    }

    @ViewBuilder
    private func conversation(selfId: UserID?) -> some View {
        let lines = pop.lines
        let hidden = lines.count - AppConstants.maxPopLines
        if hidden > 0 {
            Text("\(hidden) earlier")
                .font(theme.typography.caption)
                .foregroundStyle(theme.colors.textTertiary)
        }
        ForEach(lines.suffix(AppConstants.maxPopLines)) { line in
            text(for: line, isSelf: line.senderId == selfId)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    @ViewBuilder
    private func text(for line: ActivePop.Line, isSelf: Bool) -> some View {
        if pop.isSystemNote {
            Text(line.text).font(theme.typography.caption.italic()).foregroundStyle(theme.colors.textSecondary)
        } else {
            ConversationLine(name: line.senderName, isSelf: isSelf, text: line.text)
        }
    }

    @ViewBuilder
    private func confirmButton(_ c: PendingConfirmation) -> some View {
        if controller.session.confirmedPopId == c.id {
            PillButton(title: "Confirmed", systemImage: "checkmark",
                       tint: theme.colors.onConfirm, fill: theme.colors.confirm) {}
                .allowsHitTesting(false)
        } else {
            PillButton(title: "\(controller.prefs.summonHotkey.spelledOut) to confirm") {
                controller.session.confirm(c.id)
            }
        }
    }

    private func replyButton(title: String = "Reply") -> some View {
        PillButton(title: title, systemImage: "arrowshape.turn.up.left") {
            if let target = pop.replyTarget { controller.showInput(reply: target) }
        }
    }
}
