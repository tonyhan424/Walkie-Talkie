import SwiftUI

/// Root of the overlay canvas. Resolves the active theme from preferences and
/// lays sections out from the snapped corner toward the centre of the screen.
struct OverlayRootView: View {
    let controller: OverlayController

    var body: some View {
        let prefs = controller.prefs
        let theme = ThemeRegistry.theme(id: prefs.activeThemeID, scale: prefs.uiScale)
        OverlayContent(controller: controller)
            .environment(\.walkieTheme, theme)
            .environment(\.colorScheme, theme.materials.forceDarkAppearance ? .dark : .light)
    }
}

private enum OverlaySection: Hashable {
    case lobby, cluster, talk, history
}

private struct OverlayContent: View {
    @Environment(\.walkieTheme) private var theme
    let controller: OverlayController

    var body: some View {
        let ui = controller.ui
        let session = controller.session
        let corner = ui.corner
        let hAlign: HorizontalAlignment = corner.isLeft ? .leading : .trailing
        let anchor = Self.anchor(for: corner)

        VStack(alignment: hAlign, spacing: theme.metrics.stackSpacing) {
            ForEach(sections(ui: ui, session: session), id: \.self) { section in
                view(for: section, session: session)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: anchor)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: Alignment(horizontal: hAlign, vertical: corner.isTop ? .top : .bottom))
        .padding(theme.metrics.canvasPadding)
        .coordinateSpace(name: OverlayCoordinateSpace.name)
        .onPreferenceChange(OverlayRegionsKey.self) { regions in
            MainActor.assumeIsolated { controller.updateRegions(regions) }
        }
        .animation(theme.motion.popInAnimation, value: session.activePop)
        .animation(theme.motion.toggleAnimation, value: ui.isHistoryOpen)
        .animation(theme.motion.toggleAnimation, value: ui.isInputVisible)
        .animation(theme.motion.toggleAnimation, value: ui.sentNote)
        .animation(theme.motion.toggleAnimation, value: corner)
    }

    private static func anchor(for corner: ScreenCorner) -> UnitPoint {
        switch corner {
        case .topLeft: return .topLeading
        case .topRight: return .topTrailing
        case .bottomLeft: return .bottomLeading
        case .bottomRight: return .bottomTrailing
        }
    }

    /// Ordered from the corner inward; bottom corners reverse the stack.
    private func sections(ui: OverlayUIState, session: RoomSession) -> [OverlaySection] {
        var s: [OverlaySection] = []
        if session.room == nil {
            if !ui.isLockedIn { s.append(.lobby) }
        } else {
            // The message takes the corner; the teammate cluster steps aside for it.
            let isTalking = session.activePop != nil || ui.isInputVisible || ui.sentNote != nil
            if !ui.isLockedIn {
                if !isTalking || ui.isHistoryOpen { s.append(.cluster) }
            }
            if isTalking { s.append(.talk) }
            if !ui.isLockedIn, ui.isHistoryOpen { s.append(.history) }
        }
        return ui.corner.isTop ? s : s.reversed()
    }

    @ViewBuilder
    private func view(for section: OverlaySection, session: RoomSession) -> some View {
        switch section {
        case .lobby: LobbyView(controller: controller)
        case .cluster: IconStateView(controller: controller)
        case .talk: TalkView(controller: controller)
        case .history: HistoryStateView(controller: controller)
        }
    }
}

/// The message on screen and, under it, the line you are typing. A reply is typed
/// right in the message's card; a new message gets the same kind of card.
private struct TalkView: View {
    @Environment(\.walkieTheme) private var theme
    let controller: OverlayController

    var body: some View {
        let ui = controller.ui
        let pop = controller.session.activePop
        let isJoined = controller.isReplyingToActivePop

        VStack(alignment: .leading, spacing: isJoined ? 0 : theme.metrics.stackSpacing) {
            if let pop {
                MessagePopView(controller: controller, pop: pop, isJoined: isJoined)
                    .id(pop.id)
                    .transition(.opacity)
            }
            if ui.isInputVisible || ui.sentNote != nil {
                // The sent note takes over the input bar's place without a cross-fade.
                ZStack {
                    if let note = ui.sentNote {
                        NoteView(note: note).id(note.id).transition(.identity)
                    } else {
                        InputBarView(controller: controller, isJoined: isJoined).transition(.identity)
                    }
                }
                .transition(.opacity)
            }
        }
        .walkieCard(highlighted: pop?.isProtected ?? false, isVisible: isJoined)
    }
}
