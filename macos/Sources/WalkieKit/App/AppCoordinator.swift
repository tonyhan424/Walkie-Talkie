import AppKit
import Observation

/// Composition root: builds every service and wires them together.
/// Swap `WebSocketRoomTransport` or `AnonymousAuthProvider` here and nothing else changes.
@MainActor
public final class AppCoordinator: NSObject, NSApplicationDelegate {
    /// `WALKIE_DEFAULTS_SUITE` keeps a demo run's settings and identity apart from your own.
    private let defaults = ProcessInfo.processInfo.environment["WALKIE_DEFAULTS_SUITE"]
        .flatMap(UserDefaults.init(suiteName:)) ?? .standard
    public private(set) lazy var prefs = UserPreferences(defaults: defaults)
    private var auth: AnonymousAuthProvider!
    private var transport: WebSocketRoomTransport!
    private var session: RoomSession!
    private var overlay: OverlayController!
    private var hotkeys: GlobalHotkeyManager!
    private var idle: IdleTimeMonitor!
    private var nudge: NudgePlayer!
    private var statusMenu: StatusMenuController!
    private var connectedServerURL = ""

    public override init() { super.init() }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let prefs = self.prefs
        auth = AnonymousAuthProvider(defaults: defaults)
        transport = WebSocketRoomTransport(url: { URL(string: prefs.serverURL) })
        session = RoomSession(transport: transport, auth: auth, fadeDuration: { prefs.fadeDuration })
        nudge = NudgePlayer(isEnabled: { prefs.soundNudgeEnabled })
        session.onMention = { [weak self] in self?.nudge.play() }

        overlay = OverlayController(session: session, prefs: prefs)
        overlay.start()

        idle = IdleTimeMonitor(threshold: { prefs.idleTimeout })
        idle.onChange = { [weak self] presence in self?.session.updateLocalPresence(presence) }
        idle.start()

        hotkeys = GlobalHotkeyManager()
        registerHotkeys()

        statusMenu = StatusMenuController(session: session, overlay: overlay, prefs: prefs)

        connectedServerURL = prefs.serverURL
        session.connect()
        if let code = prefs.lastRoomCode, !prefs.displayName.isEmpty {
            session.join(code: code, displayName: prefs.displayName)
        }
        rememberRoomCode()
        reconnectOnServerChange()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        hotkeys?.unregisterAll()
        transport?.disconnect()
    }

    private func registerHotkeys() {
        hotkeys.unregisterAll()
        if hotkeys.register(prefs.summonHotkey, handler: { [weak self] in self?.overlay.summon() }) == nil {
            NSLog("Walkie-Talkie: could not register summon hotkey \(prefs.summonHotkey.displayString)")
        }
        if hotkeys.register(prefs.historyHotkey, handler: { [weak self] in self?.overlay.toggleHistory() }) == nil {
            NSLog("Walkie-Talkie: could not register history hotkey \(prefs.historyHotkey.displayString)")
        }
    }

    /// Keep the last room so the app rejoins it on launch.
    private func rememberRoomCode() {
        withObservationTracking {
            if let code = session.room?.roomCode { prefs.lastRoomCode = code }
        } onChange: { [weak self] in
            Task { @MainActor in self?.rememberRoomCode() }
        }
    }

    /// Reconnect when the relay URL is edited in the lobby.
    private func reconnectOnServerChange() {
        withObservationTracking {
            _ = prefs.serverURL
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.prefs.serverURL != self.connectedServerURL {
                    self.connectedServerURL = self.prefs.serverURL
                    self.transport.disconnect()
                    self.transport.connect()
                }
                self.reconnectOnServerChange()
            }
        }
    }

    /// Called by the menu after hotkeys are remapped.
    public func reloadHotkeys() { registerHotkeys() }
}
