import AppKit

/// The app's walkie-talkie glyph, drawn on an 18 × 18 pt grid. It is a template
/// image, so the menu bar (or a SwiftUI foreground style) supplies the colour.
enum WalkieIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            // Body, antenna and volume knob.
            rounded(5, 1, 8, 11.5, radius: 2).fill()
            rounded(5.5, 9, 1.5, 8.5, radius: 0.75).fill()
            rounded(9.5, 11, 2, 2.75, radius: 0.5).fill()
            // Screen and speaker grille, cut out of the body.
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            rounded(6.5, 7.5, 5, 3, radius: 0.5).fill()
            rounded(6.5, 5, 5, 1, radius: 0.5).fill()
            rounded(6.5, 3, 5, 1, radius: 0.5).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Walkie-Talkie"
        return image
    }()

    private static func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: radius, yRadius: radius)
    }
}
