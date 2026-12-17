import AppKit

/// Menu bar item: the always-available way back from "Truly Locked In",
/// plus room, corner, theme and sound options.
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let session: RoomSession
    private let overlay: OverlayController
    private let prefs: UserPreferences
    private let item: NSStatusItem
    private let menu = NSMenu()

    init(session: RoomSession, overlay: OverlayController, prefs: UserPreferences) {
        self.session = session
        self.overlay = overlay
        self.prefs = prefs
        self.item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        item.button?.image = NSImage(systemSymbolName: "antenna.radiowaves.left.and.right",
                                     accessibilityDescription: "Walkie-Talkie")
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if let room = session.room {
            menu.addItem(action("Room \(room.roomCode) · copy code") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(room.roomCode, forType: .string)
            })
            menu.addItem(.separator())
        }

        menu.addItem(action("Say something  \(prefs.summonHotkey.displayString)") { [overlay] in overlay.showInput(reply: nil) })
        menu.addItem(action("History  \(prefs.historyHotkey.displayString)") { [overlay] in overlay.toggleHistory() })
        let lock = action("Truly Locked In (hide overlay)") { [overlay, prefs] in overlay.setLockedIn(!prefs.isLockedIn) }
        lock.state = prefs.isLockedIn ? .on : .off
        menu.addItem(lock)
        menu.addItem(.separator())

        menu.addItem(submenu("Corner", ScreenCorner.allCases.map { corner in
            let i = action(corner.displayName) { [overlay] in overlay.snap(to: corner) }
            i.state = prefs.snappedCorner == corner ? .on : .off
            return i
        }))
        menu.addItem(submenu("Theme", ThemeRegistry.all.map { theme in
            let i = action(theme.name) { [prefs] in prefs.activeThemeID = theme.id }
            i.state = prefs.activeThemeID == theme.id ? .on : .off
            return i
        }))
        menu.addItem(submenu("Size", [0.85, 1.0, 1.15, 1.3].map { scale in
            let i = action("\(Int(scale * 100))%") { [prefs] in prefs.uiScale = scale }
            i.state = abs(prefs.uiScale - scale) < 0.01 ? .on : .off
            return i
        }))
        let sound = action("Tick on @mention") { [prefs] in prefs.soundNudgeEnabled.toggle() }
        sound.state = prefs.soundNudgeEnabled ? .on : .off
        menu.addItem(sound)
        menu.addItem(.separator())

        if session.room != nil {
            menu.addItem(action("Leave room") { [session, prefs] in
                session.leave()
                prefs.lastRoomCode = nil
            })
        }
        menu.addItem(action("Quit Walkie-Talkie") { NSApp.terminate(nil) })
    }

    private func action(_ title: String, _ handler: @escaping @MainActor () -> Void) -> NSMenuItem {
        ClosureMenuItem(title: title, handler: handler)
    }

    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu(title: title)
        for item in items { sub.addItem(item) }
        parent.submenu = sub
        return parent
    }
}

private final class ClosureMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(title: String, handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() {
        MainActor.assumeIsolated { handler() }
    }
}
