import CoreGraphics
import Foundation

/// Samples system-wide idle time (any keyboard/mouse input) and reports
/// transitions between active and idle.
@MainActor
public final class IdleTimeMonitor {
    public var onChange: ((Presence) -> Void)?
    public private(set) var presence: Presence = .active

    private let pollInterval: TimeInterval
    private let threshold: () -> TimeInterval
    private var timer: Timer?

    public init(pollInterval: TimeInterval = AppConstants.idlePollInterval,
                threshold: @escaping () -> TimeInterval) {
        self.pollInterval = pollInterval
        self.threshold = threshold
    }

    public func start() {
        stop()
        let timer = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = pollInterval * 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        poll()
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Seconds since the last keyboard, mouse or trackpad event anywhere on the system.
    public static func systemIdleSeconds() -> TimeInterval {
        // kCGAnyInputEventType == ~0
        guard let anyInput = CGEventType(rawValue: UInt32.max) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    public func poll() {
        let next: Presence = Self.systemIdleSeconds() >= threshold() ? .idle : .active
        guard next != presence else { return }
        presence = next
        onChange?(next)
    }
}
