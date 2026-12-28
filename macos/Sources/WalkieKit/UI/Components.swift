import AppKit
import SwiftUI

/// NSVisualEffectView bridge for native translucency.
struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blending: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.state = .active
        v.material = material
        v.blendingMode = blending
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.blendingMode = blending
    }
}

/// Standard translucent card used by pops, history, input and lobby.
struct WalkieCard: ViewModifier {
    @Environment(\.walkieTheme) private var theme
    var highlighted = false
    var radius: CGFloat?

    func body(content: Content) -> some View {
        let r = radius ?? theme.metrics.cardCornerRadius
        let shape = RoundedRectangle(cornerRadius: r, style: .continuous)
        content
            .background {
                ZStack {
                    VisualEffectBlur(material: theme.materials.card, blending: theme.materials.blending)
                    theme.colors.cardFill
                    if highlighted { theme.colors.mentionFill }
                }
                .clipShape(shape)
            }
            .overlay {
                shape.strokeBorder(highlighted ? theme.colors.mentionStroke : theme.colors.cardStroke,
                                   lineWidth: theme.metrics.hairline)
            }
            .shadow(color: theme.colors.shadow, radius: theme.metrics.shadowRadius, y: 2)
    }
}

extension View {
    func walkieCard(highlighted: Bool = false, radius: CGFloat? = nil) -> some View {
        modifier(WalkieCard(highlighted: highlighted, radius: radius))
    }
}

/// Small borderless control with a hover fill.
struct IconButton: View {
    @Environment(\.walkieTheme) private var theme
    let systemName: String
    var help: String = ""
    var tint: Color?
    var font: Font?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(font ?? theme.typography.caption)
                .foregroundStyle(tint ?? theme.colors.textSecondary)
                .frame(width: theme.metrics.iconButtonSize, height: theme.metrics.iconButtonSize)
                .background(
                    RoundedRectangle(cornerRadius: theme.metrics.controlCornerRadius, style: .continuous)
                        .fill(hovering ? theme.colors.controlFillHover : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
    }
}

/// Text button ("Confirm", "Reply", "Undo").
struct PillButton: View {
    @Environment(\.walkieTheme) private var theme
    let title: String
    var systemImage: String?
    var tint: Color?
    /// Solid background instead of the usual control fill.
    var fill: Color?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: theme.metrics.rowSpacing / 2) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(theme.typography.captionEmphasis)
            .foregroundStyle(tint ?? theme.colors.textPrimary)
            .padding(.horizontal, theme.metrics.cardPadding * 0.8)
            .padding(.vertical, theme.metrics.rowSpacing * 0.6)
            .background(
                RoundedRectangle(cornerRadius: theme.metrics.controlCornerRadius, style: .continuous)
                    .fill(fill ?? (hovering ? theme.colors.controlFillHover : theme.colors.controlFill))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Thin shrinking bar. `progress` 1 → full, 0 → empty.
struct ShrinkingBar: View {
    @Environment(\.walkieTheme) private var theme
    let progress: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.colors.timerTrack)
                Capsule().fill(theme.colors.timerFill)
                    .frame(width: g.size.width * max(0, min(1, progress)))
            }
        }
        .frame(height: theme.metrics.timerBarHeight)
    }
}

/// Fade countdown for the active pop; freezes while hovered.
struct PopTimerBar: View {
    let session: RoomSession

    var body: some View {
        let paused = session.fade?.isPaused ?? true
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { context in
            ShrinkingBar(progress: session.popProgress(at: context.date))
        }
    }
}

/// Subtle ring that drains while the send cooldown runs.
struct CooldownRing: View {
    @Environment(\.walkieTheme) private var theme
    let session: RoomSession

    var body: some View {
        let running = session.cooldownUntil > Date()
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !running)) { context in
            let p = session.cooldownProgress(at: context.date)
            ZStack {
                Circle().stroke(theme.colors.timerTrack, lineWidth: theme.metrics.cooldownRingWidth)
                Circle()
                    .trim(from: 0, to: p)
                    .stroke(theme.colors.timerFill,
                            style: StrokeStyle(lineWidth: theme.metrics.cooldownRingWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: theme.metrics.cooldownRingSize, height: theme.metrics.cooldownRingSize)
            .opacity(p > 0 ? 1 : 0)
            .help(p > 0 ? "Cooling down" : "")
        }
    }
}
