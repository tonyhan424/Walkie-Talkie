import SwiftUI

struct AvatarView: View {
    @Environment(\.walkieTheme) private var theme
    let member: Member

    var body: some View {
        let idle = member.presence == .idle
        Text(member.initials)
            .font(theme.typography.initials)
            .foregroundStyle(theme.colors.avatarText)
            .frame(width: theme.metrics.avatarSize, height: theme.metrics.avatarSize)
            .background(Circle().fill(theme.avatarColor(for: member.userId)))
            .overlay(Circle().strokeBorder(theme.colors.avatarStroke, lineWidth: theme.metrics.avatarStrokeWidth))
            .saturation(idle ? theme.opacity.idleSaturation : 1)
            .opacity(idle ? theme.opacity.idleAvatar : 1)
            .help(member.displayName + (idle ? " · away" : ""))
            .accessibilityLabel(member.displayName)
    }
}

struct OverflowCircle: View {
    @Environment(\.walkieTheme) private var theme
    let count: Int

    var body: some View {
        Text("+\(count)")
            .font(theme.typography.initials)
            .foregroundStyle(theme.colors.textSecondary)
            .frame(width: theme.metrics.avatarSize, height: theme.metrics.avatarSize)
            .background(Circle().fill(theme.colors.overflowFill))
            .overlay(Circle().strokeBorder(theme.colors.avatarStroke, lineWidth: theme.metrics.avatarStrokeWidth))
    }
}

/// Default state: compact cluster of teammate circles. Click toggles History;
/// drag moves the overlay and snaps it to the nearest corner.
struct IconStateView: View {
    @Environment(\.walkieTheme) private var theme
    let controller: OverlayController

    var body: some View {
        let session = controller.session
        let ui = controller.ui
        let cluster = session.clusterTeammates()
        let showControls = ui.hoveredRegion == .cluster && !ui.isDragging

        HStack(spacing: 0) {
            if !ui.corner.isLeft { controls(shown: showControls, avatarsOnLeft: false) }
            HStack(spacing: theme.metrics.avatarSpacing) {
                if cluster.visible.isEmpty {
                    waitingPill(code: session.room?.roomCode ?? "")
                } else {
                    ForEach(cluster.visible) { AvatarView(member: $0) }
                    if cluster.overflow > 0 { OverflowCircle(count: cluster.overflow) }
                }
            }
            if ui.corner.isLeft { controls(shown: showControls, avatarsOnLeft: true) }
            if session.status != .online {
                Image(systemName: "wifi.slash")
                    .font(theme.typography.caption)
                    .foregroundStyle(theme.colors.textTertiary)
                    .padding(.leading, theme.metrics.rowSpacing)
                    .help("Reconnecting…")
            }
        }
        .padding(theme.metrics.clusterPadding)
        .walkieCard(radius: theme.metrics.pillCornerRadius)
        .contentShape(Capsule())
        .overlayRegion(.cluster)
        .onTapGesture { controller.toggleHistory() }
        .gesture(
            DragGesture(minimumDistance: 3)
                .onChanged { _ in controller.dragChanged() }
                .onEnded { _ in controller.dragEnded() }
        )
    }

    /// Always laid out, and revealed by widening from the avatars outward, so
    /// the avatars never move.
    private func controls(shown: Bool, avatarsOnLeft: Bool) -> some View {
        HStack(spacing: 0) {
            IconButton(systemName: "bubble.left.and.text.bubble.right", help: "History") { controller.toggleHistory() }
            IconButton(systemName: "eye.slash", help: "Truly Locked In (hide overlay)") { controller.setLockedIn(true) }
        }
        .padding(avatarsOnLeft ? .leading : .trailing, theme.metrics.rowSpacing)
        .fixedSize()
        .frame(width: shown ? theme.metrics.iconButtonSize * 2 + theme.metrics.rowSpacing : 0,
               alignment: avatarsOnLeft ? .leading : .trailing)
        .clipped()
        .opacity(shown ? theme.opacity.secondaryControls : 0)
        .allowsHitTesting(shown)
        .accessibilityHidden(!shown)
    }

    private func waitingPill(code: String) -> some View {
        HStack(spacing: theme.metrics.rowSpacing) {
            Image(systemName: "antenna.radiowaves.left.and.right")
            Text(code).font(theme.typography.monoCaption)
        }
        .font(theme.typography.caption)
        .foregroundStyle(theme.colors.textSecondary)
        .frame(height: theme.metrics.avatarSize)
        .padding(.horizontal, theme.metrics.rowSpacing)
        .help("Share this room code with your team")
    }
}
