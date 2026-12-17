import Foundation

/// The four corners the overlay can snap to. Content always grows from the
/// corner toward the centre of the screen.
public enum ScreenCorner: String, Codable, CaseIterable, Sendable {
    case topLeft, topRight, bottomLeft, bottomRight

    public var isTop: Bool { self == .topLeft || self == .topRight }
    public var isLeft: Bool { self == .topLeft || self == .bottomLeft }

    public var displayName: String {
        switch self {
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        }
    }

    /// Nearest corner for a point inside a rect (AppKit coordinates, y grows upward).
    public static func nearest(to point: CGPoint, in rect: CGRect) -> ScreenCorner {
        let left = point.x < rect.midX
        let top = point.y > rect.midY
        switch (top, left) {
        case (true, true): return .topLeft
        case (true, false): return .topRight
        case (false, true): return .bottomLeft
        case (false, false): return .bottomRight
        }
    }
}
