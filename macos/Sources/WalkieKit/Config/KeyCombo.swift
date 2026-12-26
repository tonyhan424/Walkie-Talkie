import Foundation

/// A remappable global shortcut, stored with Carbon virtual key codes and
/// modifier masks so it can be handed straight to `RegisterEventHotKey`.
public struct KeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: Modifiers

    public init(keyCode: UInt32, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Carbon modifier masks (cmdKey, shiftKey, optionKey, controlKey).
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public static let command = Modifiers(rawValue: 0x0100)
        public static let shift = Modifiers(rawValue: 0x0200)
        public static let option = Modifiers(rawValue: 0x0800)
        public static let control = Modifiers(rawValue: 0x1000)
    }

    /// Carbon virtual key codes used by the defaults.
    public enum Key {
        public static let tab: UInt32 = 0x30
        public static let h: UInt32 = 0x04
        public static let l: UInt32 = 0x25
    }

    /// Default summon shortcut: Shift + Tab.
    public static let defaultSummon = KeyCombo(keyCode: Key.tab, modifiers: [.shift])
    /// Default history toggle: Option + Shift + Tab.
    public static let defaultHistory = KeyCombo(keyCode: Key.tab, modifiers: [.shift, .option])

    /// Human-readable label, e.g. "⇧Tab".
    public var displayString: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option) { s += "⌥" }
        if modifiers.contains(.shift) { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        return s + keyName
    }

    /// Spelled-out label for buttons, e.g. "Shift + Tab".
    public var spelledOut: String {
        var parts: [String] = []
        if modifiers.contains(.control) { parts.append("Control") }
        if modifiers.contains(.option) { parts.append("Option") }
        if modifiers.contains(.shift) { parts.append("Shift") }
        if modifiers.contains(.command) { parts.append("Command") }
        return (parts + [keyName]).joined(separator: " + ")
    }

    private var keyName: String {
        switch keyCode {
        case Key.tab: return "Tab"
        case Key.h: return "H"
        case Key.l: return "L"
        default: return "Key\(keyCode)"
        }
    }
}
