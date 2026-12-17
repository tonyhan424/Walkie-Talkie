import AppKit

/// The low "tick" for @mentions. Everything else is silent by design.
@MainActor
public final class NudgePlayer {
    private let sound: NSSound?
    private let isEnabled: () -> Bool

    public init(soundName: String = "Tink", volume: Float = 0.25, isEnabled: @escaping () -> Bool) {
        sound = NSSound(named: NSSound.Name(soundName))
        sound?.volume = volume
        self.isEnabled = isEnabled
    }

    public func play() {
        guard isEnabled(), let sound else { return }
        sound.stop()
        sound.play()
    }
}
