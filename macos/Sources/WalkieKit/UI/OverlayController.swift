import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI

/// Owns the overlay panel: placement and corner snapping, click-through
/// toggling, the input bar's keyboard loop and focus restoration.
@MainActor
public final class OverlayController {
    public let session: RoomSession
    public let prefs: UserPreferences
    public let ui: OverlayUIState

    private let focus = FocusRestorer()
    private var panel: OverlayPanel!
    private var regions: [OverlayRegion: CGRect] = [:]
    private var mouseMonitors: [Any] = []
    private var keyMonitor: Any?
    private var sentNoteTask: Task<Void, Never>?
    private var screenObserver: NSObjectProtocol?
    private var resignKeyObserver: NSObjectProtocol?
    private var targetScreen: NSScreen?
    private var dragStartMouse: CGPoint?
    private var dragStartOrigin: CGPoint?

    public init(session: RoomSession, prefs: UserPreferences) {
        self.session = session
        self.prefs = prefs
        self.ui = OverlayUIState(corner: prefs.snappedCorner, isLockedIn: prefs.isLockedIn)
        session.isSuppressed = prefs.isLockedIn
        session.onSendFailed = { [weak self] in self?.sendFailed($0, $1) }
    }

    private var theme: WalkieTheme { ThemeRegistry.theme(id: prefs.activeThemeID, scale: prefs.uiScale) }

    // MARK: - Setup

    public func start() {
        let size = theme.metrics.canvasSize
        let panel = OverlayPanel(contentRect: NSRect(origin: .zero, size: size))
        let hosting = FirstMouseHostingView(rootView: OverlayRootView(controller: self))
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        self.panel = panel

        layoutPanel(animated: false)
        panel.orderFrontRegardless()
        installMouseMonitors()

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.targetScreen = nil
                self?.layoutPanel(animated: false)
            }
        }

        // Clicking into another app while typing just dismisses the bar (focus already moved).
        resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.ui.isInputVisible else { return }
                self.ui.input.reset()
                self.session.endReply(sent: false)
                self.ui.isInputVisible = false
                self.removeKeyMonitor()
                self.focus.forget()
            }
        }

        // Re-layout when theme or scale changes (e.g. from a future Settings window).
        observe { [weak self] in
            guard let self else { return }
            _ = self.prefs.activeThemeID
            _ = self.prefs.uiScale
            self.layoutPanel(animated: true)
        }
        // Keyboard focus is only allowed while the lobby or input bar is showing.
        observe { [weak self] in
            guard let self else { return }
            let needsKey = self.session.room == nil || self.ui.isInputVisible
            self.panel.allowsKey = needsKey
            if self.session.room != nil, !self.ui.isInputVisible, self.panel.isKeyWindow {
                self.focus.restore(from: self.panel) // joined from the lobby: hand focus back
            }
        }
    }

    // MARK: - Placement & snapping

    private func currentScreen() -> NSScreen? {
        targetScreen ?? panel?.screen ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func frame(for corner: ScreenCorner, on screen: NSScreen) -> NSRect {
        let size = theme.metrics.canvasSize
        let margin = theme.metrics.screenMargin
        // visibleFrame excludes the menu bar and Dock, so we snap just below the menu bar.
        let vf = screen.visibleFrame
        let x = corner.isLeft ? vf.minX + margin : vf.maxX - size.width - margin
        let y = corner.isTop ? vf.maxY - size.height - margin : vf.minY + margin
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    func layoutPanel(animated: Bool) {
        guard let panel, let screen = currentScreen() else { return }
        let target = frame(for: ui.corner, on: screen)
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = theme.motion.snap
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(target, display: true)
            }
        } else {
            panel.setFrame(target, display: true)
        }
    }

    func dragChanged() {
        let mouse = NSEvent.mouseLocation
        if !ui.isDragging {
            withAnimation(theme.motion.hoverAnimation) { ui.isDragging = true }
            dragStartMouse = mouse
            dragStartOrigin = panel.frame.origin
        }
        guard let startMouse = dragStartMouse, let startOrigin = dragStartOrigin else { return }
        panel.setFrameOrigin(CGPoint(x: startOrigin.x + mouse.x - startMouse.x,
                                     y: startOrigin.y + mouse.y - startMouse.y))
    }

    func dragEnded() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? currentScreen()
        withAnimation(theme.motion.hoverAnimation) { ui.isDragging = false }
        dragStartMouse = nil
        dragStartOrigin = nil
        guard let screen else { return }
        targetScreen = screen
        snap(to: ScreenCorner.nearest(to: mouse, in: screen.visibleFrame))
    }

    public func snap(to corner: ScreenCorner) {
        ui.corner = corner
        prefs.snappedCorner = corner
        layoutPanel(animated: true)
    }

    // MARK: - Click-through

    func updateRegions(_ new: [OverlayRegion: CGRect]) {
        regions = new
        refreshMouseInteractivity()
    }

    private func installMouseMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp, .scrollWheel]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshMouseInteractivity() }
        }) {
            mouseMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.refreshMouseInteractivity() }
            return event
        }) {
            mouseMonitors.append(local)
        }
    }

    /// The panel only accepts the mouse while the pointer is over a reported region.
    private func refreshMouseInteractivity() {
        guard let panel else { return }
        let p = NSEvent.mouseLocation
        let f = panel.frame
        // SwiftUI regions use a top-left origin; AppKit screen space is bottom-left.
        let local = CGPoint(x: p.x - f.minX, y: f.maxY - p.y)
        let hit = regions.first { $0.value.insetBy(dx: -2, dy: -2).contains(local) }?.key
        let interactive = hit != nil || ui.isDragging
        if panel.ignoresMouseEvents == interactive { panel.ignoresMouseEvents = !interactive }
        if ui.hoveredRegion != hit, !ui.isDragging {
            setHoveredRegion(hit)
        }
    }

    /// Hovering resizes cards. Animating the state change (rather than one view)
    /// moves a card's size and its place in the corner stack together.
    func setHoveredRegion(_ region: OverlayRegion?) {
        withAnimation(theme.motion.hoverAnimation) { ui.hoveredRegion = region }
        session.setPopHovered(region == .pop)
    }

    // MARK: - Visual states

    public func toggleHistory() {
        if ui.isLockedIn { setLockedIn(false) }
        ui.isHistoryOpen.toggle()
    }

    public func setLockedIn(_ locked: Bool) {
        ui.isLockedIn = locked
        prefs.isLockedIn = locked
        session.isSuppressed = locked
        if locked { ui.isHistoryOpen = false }
    }

    // MARK: - Input bar & focus loop

    /// Global hotkey handler: confirm a pinned confirmation, reply to the
    /// message on screen, or start a new one. Pressing it again closes the bar.
    public func summon() {
        if ui.isInputVisible {
            // Wait for the hotkey event to finish: handing focus to another app from inside it is unreliable.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.ui.isInputVisible else { return }
                self.cancelInput()
            }
            return
        }
        switch session.summonAction {
        case .confirm(let id): session.confirm(id)
        case .reply(let target): showInput(reply: target)
        case .compose: showInput(reply: nil)
        case .ignore: break
        }
    }

    public func showInput(reply: ReplyTarget?) {
        // Capture where the user was typing before we take keyboard focus.
        if !ui.isInputVisible { focus.capture() }
        guard session.room != nil else {
            // Not in a room yet: bring the lobby forward instead.
            if ui.isLockedIn { setLockedIn(false) }
            takeKeyboardFocus()
            return
        }
        ui.input.prepare(reply: reply, maxChars: session.limits.maxMessageChars, members: session.teammates)
        ui.sentNote = nil
        ui.isInputVisible = true
        if let reply { session.beginReply(to: reply) } else { session.endReply(sent: false) }
        takeKeyboardFocus()
        installKeyMonitor()
    }

    /// The input bar is open as a reply to the message on screen, so both share one card.
    var isReplyingToActivePop: Bool {
        guard ui.isInputVisible, session.isPopHeld, let target = ui.input.replyTarget else { return false }
        return session.activePop?.replyTarget?.root.id == target.root.id
    }

    /// Esc: clear the text, close the bar, return focus.
    public func cancelInput() {
        ui.input.reset()
        session.endReply(sent: false)
        closeInput()
    }

    private func submit(asConfirmation: Bool) {
        let input = ui.input
        let outcome = session.send(input.text,
                                   requiresConfirmation: asConfirmation,
                                   replyTo: input.replyTarget)
        switch outcome {
        case .sent:
            session.endReply(sent: true)
            showNote(SentNote(text: input.text.trimmingCharacters(in: .whitespacesAndNewlines)),
                     for: theme.motion.sentTotal)
            input.reset()
            closeInput()
        case .empty:
            cancelInput()
        case .tooLong(let limit):
            input.feedback = "Keep it under \(limit) characters."
        case .notInRoom:
            input.feedback = "Not connected. Retrying…"
        }
    }

    /// Purely visual: focus is already back in your app while it plays.
    private func showNote(_ note: SentNote, for duration: TimeInterval) {
        ui.sentNote = note
        sentNoteTask?.cancel()
        sentNoteTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.ui.sentNote = nil
        }
    }

    private func sendFailed(_ text: String, _ reason: String) {
        if ui.isInputVisible {
            ui.input.feedback = "Your last message was not sent. \(reason)" // don't cover what you are typing now
        } else {
            showNote(SentNote(text: text, failure: reason), for: AppConstants.failedNoteDuration)
        }
    }

    /// The live text editor behind the input bar while it has focus.
    var inputEditor: NSTextView? { panel?.firstResponder as? NSTextView }

    private func takeKeyboardFocus() {
        panel.allowsKey = true
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func closeInput() {
        ui.isInputVisible = false
        removeKeyMonitor()
        panel.allowsKey = session.room == nil
        // Put the caret back where it was.
        focus.restore(from: panel)
        panel.orderFrontRegardless()
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return event }
                return self.handleKey(event) ? nil : event
            }
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// Returns true when the key was consumed.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard ui.isInputVisible, event.window === panel else { return false }
        let input = ui.input
        switch Int(event.keyCode) {
        case kVK_Escape:
            cancelInput()
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if input.hasSuggestions && !event.modifierFlags.contains(.command) {
                input.acceptSuggestion()
            } else {
                submit(asConfirmation: event.modifierFlags.contains(.command) || input.requiresConfirmation)
            }
            return true
        case kVK_Tab:
            if input.hasSuggestions { input.acceptSuggestion() } else if !event.isARepeat { input.toggleConfirmation() }
            return true
        case kVK_DownArrow where input.hasSuggestions:
            input.moveSelection(1)
            return true
        case kVK_UpArrow where input.hasSuggestions:
            input.moveSelection(-1)
            return true
        default:
            return false
        }
    }

    // MARK: - Observation helper

    /// Re-runs `body` whenever any observable value it reads changes.
    private func observe(_ body: @escaping @MainActor () -> Void) {
        withObservationTracking {
            body()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe(body) }
        }
    }
}
