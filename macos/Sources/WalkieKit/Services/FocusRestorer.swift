import AppKit

/// Remembers which app was frontmost when the overlay took focus and hands
/// focus straight back to it, so the caret returns to where you were typing.
@MainActor
public final class FocusRestorer {
    private var previous: NSRunningApplication?
    /// Used if we are still frontmost at the next capture.
    private var lastRestored: NSRunningApplication?
    private var checkTask: Task<Void, Never>?

    public init() {}

    /// Capture the current frontmost app (ignored if it is us).
    public func capture() {
        checkTask?.cancel()
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previous = front
        } else if previous == nil {
            previous = lastRestored
        }
    }

    /// Reactivate the captured app, if it is still running. macOS may ignore the
    /// request, so check shortly after and ask again while we still have the keyboard.
    public func restore(from panel: NSPanel) {
        guard let app = previous else { return }
        previous = nil
        guard !app.isTerminated else { return }
        lastRestored = app
        activate(app)
        checkTask?.cancel()
        checkTask = Task {
            for _ in 0..<4 {
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled, !app.isTerminated, NSApp.isActive || panel.isKeyWindow else { return }
                if panel.isKeyWindow {
                    // A non-activating panel can keep the keyboard even when another app is frontmost.
                    panel.orderOut(nil)
                    panel.orderFrontRegardless()
                }
                activate(app)
            }
        }
    }

    private func activate(_ app: NSRunningApplication) {
        NSApp.yieldActivation(to: app)
        app.activate(options: [])
    }

    public func forget() {
        checkTask?.cancel()
        previous = nil
    }
}
