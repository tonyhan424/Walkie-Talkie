import AppKit
import SwiftUI

/// Borderless, transparent, always-on-top panel that floats over full-screen
/// apps, follows you across Spaces and is excluded from screen sharing.
final class OverlayPanel: NSPanel {
    /// Only the lobby and the input bar need keyboard focus.
    var allowsKey = false

    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Invisible to Zoom / Meet / Discord / screenshots.
        sharingType = .none
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        // Click-through until the pointer is over an icon, pop or card.
        ignoresMouseEvents = true
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
}

/// Lets the first click on a non-key panel hit SwiftUI controls immediately.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
