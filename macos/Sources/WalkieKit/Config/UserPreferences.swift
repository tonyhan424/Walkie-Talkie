import Foundation
import Observation

/// Every user-configurable value, backed by `UserDefaults`. A future Settings
/// window binds straight to these properties.
@Observable
public final class UserPreferences {
    public enum Key: String, CaseIterable {
        case snappedCorner = "walkie.snappedCorner"
        case summonHotkey = "walkie.summonHotkey"
        case historyHotkey = "walkie.historyHotkey"
        case fadeDuration = "walkie.fadeDuration"
        case idleTimeout = "walkie.idleTimeout"
        case soundNudgeEnabled = "walkie.soundNudgeEnabled"
        case activeThemeID = "walkie.activeThemeID"
        case uiScale = "walkie.uiScale"
        case serverURL = "walkie.serverURL"
        case displayName = "walkie.displayName"
        case lastRoomCode = "walkie.lastRoomCode"
        case isLockedIn = "walkie.isLockedIn"
    }

    @ObservationIgnored private let defaults: UserDefaults

    public var snappedCorner: ScreenCorner { didSet { defaults.set(snappedCorner.rawValue, forKey: Key.snappedCorner.rawValue) } }
    public var summonHotkey: KeyCombo { didSet { store(summonHotkey, .summonHotkey) } }
    public var historyHotkey: KeyCombo { didSet { store(historyHotkey, .historyHotkey) } }
    /// Seconds a normal pop stays visible before fading.
    public var fadeDuration: TimeInterval { didSet { defaults.set(fadeDuration, forKey: Key.fadeDuration.rawValue) } }
    /// Seconds without input before you are shown as inactive.
    public var idleTimeout: TimeInterval { didSet { defaults.set(idleTimeout, forKey: Key.idleTimeout.rawValue) } }
    /// Play a quiet tick when someone @mentions you.
    public var soundNudgeEnabled: Bool { didSet { defaults.set(soundNudgeEnabled, forKey: Key.soundNudgeEnabled.rawValue) } }
    public var activeThemeID: String { didSet { defaults.set(activeThemeID, forKey: Key.activeThemeID.rawValue) } }
    /// Multiplier applied to every layout metric and font size (0.75 – 1.5).
    public var uiScale: Double { didSet { defaults.set(uiScale, forKey: Key.uiScale.rawValue) } }
    public var serverURL: String { didSet { defaults.set(serverURL, forKey: Key.serverURL.rawValue) } }
    public var displayName: String { didSet { defaults.set(displayName, forKey: Key.displayName.rawValue) } }
    public var lastRoomCode: String? { didSet { defaults.set(lastRoomCode, forKey: Key.lastRoomCode.rawValue) } }
    /// "Truly Locked In": overlay hidden locally, socket stays connected.
    public var isLockedIn: Bool { didSet { defaults.set(isLockedIn, forKey: Key.isLockedIn.rawValue) } }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        snappedCorner = defaults.string(forKey: Key.snappedCorner.rawValue).flatMap(ScreenCorner.init(rawValue:)) ?? .topRight
        summonHotkey = Self.load(KeyCombo.self, .summonHotkey, from: defaults) ?? .defaultSummon
        historyHotkey = Self.load(KeyCombo.self, .historyHotkey, from: defaults) ?? .defaultHistory
        fadeDuration = (defaults.object(forKey: Key.fadeDuration.rawValue) as? Double) ?? AppConstants.defaultFadeDuration
        idleTimeout = (defaults.object(forKey: Key.idleTimeout.rawValue) as? Double) ?? AppConstants.defaultIdleTimeout
        soundNudgeEnabled = (defaults.object(forKey: Key.soundNudgeEnabled.rawValue) as? Bool) ?? true
        activeThemeID = defaults.string(forKey: Key.activeThemeID.rawValue) ?? WalkieTheme.paper.id
        uiScale = min(1.5, max(0.75, (defaults.object(forKey: Key.uiScale.rawValue) as? Double) ?? 1.0))
        serverURL = defaults.string(forKey: Key.serverURL.rawValue) ?? AppConstants.defaultServerURL
        displayName = defaults.string(forKey: Key.displayName.rawValue) ?? NSFullUserName().components(separatedBy: " ").first ?? ""
        lastRoomCode = defaults.string(forKey: Key.lastRoomCode.rawValue)
        isLockedIn = defaults.bool(forKey: Key.isLockedIn.rawValue)
    }

    /// Restore every value to its default.
    public func resetAll() {
        for key in Key.allCases { defaults.removeObject(forKey: key.rawValue) }
        let fresh = UserPreferences(defaults: defaults)
        snappedCorner = fresh.snappedCorner
        summonHotkey = fresh.summonHotkey
        historyHotkey = fresh.historyHotkey
        fadeDuration = fresh.fadeDuration
        idleTimeout = fresh.idleTimeout
        soundNudgeEnabled = fresh.soundNudgeEnabled
        activeThemeID = fresh.activeThemeID
        uiScale = fresh.uiScale
        serverURL = fresh.serverURL
        isLockedIn = fresh.isLockedIn
    }

    private func store<T: Encodable>(_ value: T, _ key: Key) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key.rawValue) }
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: Key, from defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key.rawValue) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
