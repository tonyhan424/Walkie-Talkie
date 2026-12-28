import AppKit
import SwiftUI

/// A scroll view that can only move up and down. SwiftUI's own
/// `ScrollView(.vertical)` still let a trackpad nudge the content sideways.
/// Content is hosted separately, so pass any environment values it needs.
struct VerticalScrollView<Content: View>: NSViewRepresentable {
    @ViewBuilder var content: Content

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.contentView = VerticalClipView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.horizontalScrollElasticity = .none
        scroll.verticalScrollElasticity = .automatic

        let host = FirstMouseHostingView(rootView: content)
        host.sizingOptions = [.intrinsicContentSize]
        host.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = host
        NSLayoutConstraint.activate([
            host.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            host.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            host.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        (scroll.documentView as? FirstMouseHostingView<Content>)?.rootView = content
    }
}

/// Pins x to 0 on each path AppKit uses to move the content (scrolling,
/// bouncing, autoscroll while selecting text), so it cannot go sideways.
final class VerticalClipView: NSClipView {
    override var isFlipped: Bool { true }

    override func setBoundsOrigin(_ newOrigin: NSPoint) {
        super.setBoundsOrigin(NSPoint(x: 0, y: newOrigin.y))
    }

    override func scroll(to newOrigin: NSPoint) {
        super.scroll(to: NSPoint(x: 0, y: newOrigin.y))
    }

    override var bounds: NSRect {
        get { super.bounds }
        set { super.bounds = NSRect(origin: NSPoint(x: 0, y: newValue.origin.y), size: newValue.size) }
    }

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var bounds = super.constrainBoundsRect(proposedBounds)
        bounds.origin.x = 0
        return bounds
    }
}
