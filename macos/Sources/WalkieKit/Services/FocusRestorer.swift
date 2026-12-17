import AppKit

/// Remembers which app was frontmost when the overlay took focus and hands
/// focus straight back to it, so the caret returns to where you were typing.
@MainActor
public final class FocusRestorer {
    private var previous: NSRunningApplication?

    public init() {}

    public var hasCapturedApp: Bool { previous != nil }

    /// Capture the current frontmost app (ignored if it is us).
    public func capture() {
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previous = front
        }
    }

    /// Reactivate the captured app, if it is still running.
    public func restore() {
        guard let app = previous else { return }
        previous = nil
        guard !app.isTerminated else { return }
        NSApp.yieldActivation(to: app)
        app.activate(options: [])
    }

    public func forget() { previous = nil }
}
