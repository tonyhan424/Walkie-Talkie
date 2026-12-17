import SwiftUI

/// Parts of the overlay that accept the mouse. Everything else is click-through.
public enum OverlayRegion: String, Hashable, Sendable {
    case cluster, pop, history, input, lobby
}

enum OverlayCoordinateSpace {
    static let name = "walkie.overlay"
}

struct OverlayRegionsKey: PreferenceKey {
    static let defaultValue: [OverlayRegion: CGRect] = [:]
    static func reduce(value: inout [OverlayRegion: CGRect], nextValue: () -> [OverlayRegion: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Report this view's frame so the controller can make it interactive.
    func overlayRegion(_ region: OverlayRegion) -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(key: OverlayRegionsKey.self,
                                       value: [region: proxy.frame(in: .named(OverlayCoordinateSpace.name))])
            }
        )
    }
}
