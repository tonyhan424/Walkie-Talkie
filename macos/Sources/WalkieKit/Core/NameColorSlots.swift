import Foundation

/// Gives each person a color slot of their own. The slot comes from their user
/// id, so it is the same every time; if someone already has it, the next free one
/// is used. Only once every slot is taken do people share.
public struct NameColorSlots: Equatable, Sendable {
    public static let count = 8

    private var slots: [UserID: Int] = [:]

    public init() {}

    public mutating func assign(_ userId: UserID) {
        guard slots[userId] == nil else { return }
        let preferred = Self.preferredSlot(for: userId)
        let taken = Set(slots.values)
        slots[userId] = (0..<Self.count).map { (preferred + $0) % Self.count }.first { !taken.contains($0) } ?? preferred
    }

    public func slot(for userId: UserID) -> Int { slots[userId] ?? Self.preferredSlot(for: userId) }

    /// Swift's own hash changes on every launch, so use a fixed one.
    static func preferredSlot(for userId: UserID) -> Int {
        let hash = userId.utf8.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1) }
        return Int(hash % UInt64(count))
    }
}
