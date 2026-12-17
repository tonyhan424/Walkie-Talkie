import SwiftUI

/// First-run card: pick a display name, then create a room or join with a code.
struct LobbyView: View {
    @Environment(\.walkieTheme) private var theme
    let controller: OverlayController
    @State private var name = ""
    @State private var code = ""
    @State private var showServer = false
    @State private var server = ""

    var body: some View {
        let session = controller.session
        let prefs = controller.prefs

        VStack(alignment: .leading, spacing: theme.metrics.sectionSpacing) {
            HStack {
                Text("Walkie-Talkie").font(theme.typography.title).foregroundStyle(theme.colors.textPrimary)
                Spacer(minLength: 0)
                IconButton(systemName: "gearshape", help: "Server") { showServer.toggle() }
                IconButton(systemName: "eye.slash", help: "Hide") { controller.setLockedIn(true) }
            }

            field("Your name", text: $name)
            HStack(spacing: theme.metrics.rowSpacing) {
                field("Room code", text: $code, mono: true)
                    .onSubmit { join() }
                PillButton(title: "Join") { join() }
                    .disabled(code.isEmpty || name.isEmpty)
            }
            HStack(spacing: theme.metrics.rowSpacing) {
                PillButton(title: "Create room", systemImage: "plus") {
                    prefs.displayName = name
                    session.createRoom(displayName: name)
                }
                .disabled(name.isEmpty)
                if session.isJoining { ProgressView().controlSize(.small) }
                Spacer(minLength: 0)
            }

            if showServer {
                field("ws://host:8787/ws", text: $server, mono: true)
                    .onSubmit { prefs.serverURL = server }
                Text("Press Return to save. Reconnects automatically.")
                    .font(theme.typography.caption).foregroundStyle(theme.colors.textTertiary)
            }

            if let error = session.lastError {
                Text(error).font(theme.typography.caption).foregroundStyle(theme.colors.danger)
                    .fixedSize(horizontal: false, vertical: true)
            } else if session.status != .online {
                Text("Connecting to \(prefs.serverURL)…")
                    .font(theme.typography.caption).foregroundStyle(theme.colors.textTertiary)
            }
        }
        .padding(theme.metrics.cardPadding)
        .frame(width: theme.metrics.inputWidth, alignment: .leading)
        .walkieCard()
        .overlayRegion(.lobby)
        .onAppear {
            name = prefs.displayName
            code = prefs.lastRoomCode ?? ""
            server = prefs.serverURL
        }
    }

    private func join() {
        guard !code.isEmpty, !name.isEmpty else { return }
        controller.prefs.displayName = name
        controller.session.join(code: code, displayName: name)
    }

    private func field(_ placeholder: String, text: Binding<String>, mono: Bool = false) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(mono ? theme.typography.monoCaption : theme.typography.body)
            .foregroundStyle(theme.colors.textPrimary)
            .padding(.horizontal, theme.metrics.rowSpacing)
            .padding(.vertical, theme.metrics.rowSpacing * 0.8)
            .background(
                RoundedRectangle(cornerRadius: theme.metrics.controlCornerRadius, style: .continuous)
                    .fill(theme.colors.controlFill)
            )
    }
}
