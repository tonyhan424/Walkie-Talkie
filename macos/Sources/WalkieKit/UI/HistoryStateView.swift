import SwiftUI

/// Mini Discord-style card. Only shows what persists: pending confirmations
/// first, then mini threads, newest at the top. Grows up to a fixed height, then
/// scrolls. Normal messages are never saved.
struct HistoryStateView: View {
    @Environment(\.walkieTheme) private var theme
    let controller: OverlayController
    @Environment(\.colorScheme) private var colorScheme
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        let session = controller.session
        VStack(alignment: .leading, spacing: theme.metrics.sectionSpacing) {
            header(session)
            if let pending = session.pendingClose {
                UndoBar(session: session, pending: pending)
            }
            VerticalScrollView {
                content(session)
                    .frame(width: theme.metrics.historyWidth - theme.metrics.cardPadding * 2, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(GeometryReader { proxy in
                        Color.clear
                            .onAppear { contentHeight = proxy.size.height }
                            .onChange(of: proxy.size.height) { _, height in contentHeight = height }
                    })
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.walkieTheme, theme)
                    .environment(\.colorScheme, colorScheme)
            }
            .frame(height: min(contentHeight, theme.metrics.historyMaxHeight))
            // The scroll bar sits in the card's edge padding, clear of the buttons.
            .padding(.trailing, -theme.metrics.cardPadding)
        }
        .padding(theme.metrics.cardPadding)
        .frame(width: theme.metrics.historyWidth, alignment: .leading)
        .walkieCard()
        .overlayRegion(.history)
    }

    private func header(_ session: RoomSession) -> some View {
        HStack(spacing: theme.metrics.rowSpacing) {
            Text(session.room?.roomCode ?? "")
                .font(theme.typography.monoCaption)
                .foregroundStyle(theme.colors.textSecondary)
                .textSelection(.enabled)
                .help("Room code")
            Text("· \(session.members.count) here")
                .font(theme.typography.caption)
                .foregroundStyle(theme.colors.textTertiary)
            Spacer(minLength: 0)
            IconButton(systemName: "xmark", help: "Close history") { controller.toggleHistory() }
        }
    }

    @ViewBuilder
    private func content(_ session: RoomSession) -> some View {
        VStack(alignment: .leading, spacing: theme.metrics.sectionSpacing) {
            if session.pendingConfirmations.isEmpty && session.visibleThreads.isEmpty {
                Text("Nothing pinned. Normal messages fade and are never saved.")
                    .font(theme.typography.caption)
                    .foregroundStyle(theme.colors.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !session.pendingConfirmations.isEmpty {
                sectionTitle("Waiting for confirmation")
                ForEach(session.pendingConfirmations) { ConfirmationRow(session: session, confirmation: $0) }
            }
            if !session.visibleThreads.isEmpty {
                sectionTitle("Threads")
                ForEach(session.visibleThreads) { ThreadRow(controller: controller, thread: $0) }
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(theme.typography.captionEmphasis)
            .foregroundStyle(theme.colors.textTertiary)
    }
}

private struct ConfirmationRow: View {
    @Environment(\.walkieTheme) private var theme
    let session: RoomSession
    let confirmation: PendingConfirmation

    var body: some View {
        let selfId = session.selfId ?? ""
        let confirmed = confirmation.confirmedUserIds.compactMap { session.member($0)?.displayName }
        let waiting = confirmation.expectedUserIds
            .filter { !confirmation.confirmedUserIds.contains($0) }
            .compactMap { session.member($0)?.displayName }

        VStack(alignment: .leading, spacing: theme.metrics.rowSpacing / 2) {
            MessageLine(name: confirmation.message.senderName, nameColor: nameColor(confirmation.message.senderId),
                        text: confirmation.message.text)
            HStack(spacing: theme.metrics.rowSpacing) {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(confirmed.isEmpty ? theme.colors.textTertiary : theme.colors.confirm)
                Text(statusLine(confirmed: confirmed, waiting: waiting))
                    .foregroundStyle(theme.colors.textTertiary)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if confirmation.awaitsConfirmation(from: selfId) {
                    PillButton(title: "Confirm", systemImage: "checkmark", tint: theme.colors.confirm) {
                        session.confirm(confirmation.id)
                    }
                }
            }
            .font(theme.typography.caption)
        }
    }

    private func nameColor(_ id: UserID) -> Color { theme.colors.nameColors[session.nameColors.slot(for: id)] }

    private func statusLine(confirmed: [String], waiting: [String]) -> String {
        var parts: [String] = []
        if !confirmed.isEmpty { parts.append(confirmed.joined(separator: ", ")) }
        if !waiting.isEmpty { parts.append("waiting on " + waiting.joined(separator: ", ")) }
        return parts.isEmpty ? "No one has confirmed yet" : parts.joined(separator: " · ")
    }
}

private struct ThreadRow: View {
    @Environment(\.walkieTheme) private var theme
    let controller: OverlayController
    let thread: MiniThread

    private func nameColor(_ id: UserID) -> Color {
        theme.colors.nameColors[controller.session.nameColors.slot(for: id)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.metrics.rowSpacing / 2) {
            MessageLine(name: thread.root.senderName, nameColor: nameColor(thread.root.senderId), text: thread.root.text)
            ForEach(thread.replies) { reply in
                MessageLine(name: reply.senderName, nameColor: nameColor(reply.senderId), text: reply.text, isReply: true,
                            isPending: controller.session.confirmation(reply.id) != nil)
            }
            HStack(spacing: theme.metrics.rowSpacing) {
                PillButton(title: "Reply", systemImage: "arrowshape.turn.up.left") {
                    controller.showInput(reply: .thread(id: thread.id, root: thread.root))
                }
                PillButton(title: "Close", systemImage: "xmark", tint: theme.colors.textSecondary) {
                    controller.session.closeThread(thread.id)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

private struct MessageLine: View {
    @Environment(\.walkieTheme) private var theme
    let name: String
    let nameColor: Color
    let text: String
    var isReply = false
    /// A confirmation that is still waiting on someone.
    var isPending = false

    var body: some View {
        (Text(name).font(theme.typography.captionEmphasis).foregroundColor(nameColor)
            + Text("  ")
            + Text(text).font(isReply ? theme.typography.caption : theme.typography.body).foregroundColor(theme.colors.textPrimary)
            + pendingMark)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, isReply ? theme.metrics.cardPadding : 0)
            .textSelection(.enabled)
            .help(isPending ? "Waiting for confirmation" : "")
    }

    private var pendingMark: Text {
        guard isPending else { return Text("") }
        return Text("  \(Image(systemName: "checkmark.circle"))").font(theme.typography.caption).foregroundColor(theme.colors.textTertiary)
    }
}

/// "Thread closed — Undo" with a 3-second shrinking bar.
private struct UndoBar: View {
    @Environment(\.walkieTheme) private var theme
    let session: RoomSession
    let pending: PendingThreadClose

    var body: some View {
        VStack(alignment: .leading, spacing: theme.metrics.rowSpacing / 2) {
            HStack {
                Text("Thread closed")
                    .font(theme.typography.caption)
                    .foregroundStyle(theme.colors.textSecondary)
                Spacer(minLength: 0)
                PillButton(title: "Undo", systemImage: "arrow.uturn.backward") { session.undoCloseThread() }
            }
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                let total = pending.deadline.timeIntervalSince(pending.startedAt)
                let left = pending.deadline.timeIntervalSince(context.date)
                ShrinkingBar(progress: total > 0 ? left / total : 0)
            }
        }
    }
}
