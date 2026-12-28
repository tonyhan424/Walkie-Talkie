import AppKit
import SwiftUI

/// All visual decisions live here. Views read tokens from the environment and
/// never hardcode colours, radii, spacing, opacities, fonts, sizes or timings.
public struct WalkieTheme: Identifiable {
    public var id: String
    public var name: String
    public var colors: Colors
    public var metrics: Metrics
    public var typography: Typography
    public var motion: Motion
    public var opacity: Opacities
    public var materials: Materials

    public struct Colors {
        public var cardFill: Color
        public var cardStroke: Color
        public var textPrimary: Color
        public var textSecondary: Color
        public var textTertiary: Color
        public var accent: Color
        public var mentionFill: Color
        public var mentionStroke: Color
        public var confirm: Color
        public var danger: Color
        public var timerTrack: Color
        public var timerFill: Color
        public var controlFill: Color
        public var controlFillHover: Color
        public var avatarPalette: [Color]
        /// Pastel name colors in History, one per `NameColorSlots` slot. Same hues
        /// in every theme, light on dark cards and deeper on light ones.
        public var nameColors: [Color]
        public var avatarText: Color
        public var avatarStroke: Color
        public var overflowFill: Color
        public var shadow: Color
        /// Text and icons drawn on top of `confirm`.
        public var onConfirm = Color(white: 0.10)
    }

    public struct Metrics {
        /// Size of the transparent overlay canvas anchored to the snapped corner.
        public var canvasSize: CGSize
        public var canvasPadding: CGFloat
        public var screenMargin: CGFloat
        public var avatarSize: CGFloat
        public var avatarSpacing: CGFloat
        public var avatarStrokeWidth: CGFloat
        public var clusterPadding: CGFloat
        public var cardCornerRadius: CGFloat
        public var pillCornerRadius: CGFloat
        public var controlCornerRadius: CGFloat
        public var cardPadding: CGFloat
        public var stackSpacing: CGFloat
        public var rowSpacing: CGFloat
        public var sectionSpacing: CGFloat
        /// Shared by messages, the input bar, sent notes and the lobby, so they line up.
        public var cardWidth: CGFloat
        public var historyWidth: CGFloat
        public var historyMaxHeight: CGFloat
        public var timerBarHeight: CGFloat
        public var iconButtonSize: CGFloat
        public var hairline: CGFloat
        public var shadowRadius: CGFloat
        public var suggestionRowHeight: CGFloat
    }

    public struct Typography {
        public var bodySize: CGFloat
        public var captionSize: CGFloat
        public var titleSize: CGFloat
        public var avatarInitialsSize: CGFloat
        public var bodyWeight: Font.Weight
        public var emphasisWeight: Font.Weight

        public var body: Font { .system(size: bodySize, weight: bodyWeight) }
        public var bodyEmphasis: Font { .system(size: bodySize, weight: emphasisWeight) }
        public var caption: Font { .system(size: captionSize, weight: bodyWeight) }
        public var captionEmphasis: Font { .system(size: captionSize, weight: emphasisWeight) }
        public var title: Font { .system(size: titleSize, weight: emphasisWeight) }
        public var initials: Font { .system(size: avatarInitialsSize, weight: emphasisWeight, design: .rounded) }
        public var monoCaption: Font { .system(size: captionSize, weight: bodyWeight, design: .monospaced) }
    }

    public struct Motion {
        public var popIn: Double
        public var popOut: Double
        public var snap: Double
        public var hover: Double
        public var stateToggle: Double
        public var sendFly: Double
        public var sentHold: Double
        public var sentFade: Double

        public var popInAnimation: Animation { .spring(duration: popIn, bounce: 0.15) }
        public var popOutAnimation: Animation { .easeOut(duration: popOut) }
        public var hoverAnimation: Animation { .easeInOut(duration: hover) }
        public var sendFlyAnimation: Animation { .easeIn(duration: sendFly) }
        public var sentFadeAnimation: Animation { .easeOut(duration: sentFade).delay(sendFly + sentHold) }
        /// From pressing Enter until nothing is left on screen.
        public var sentTotal: Double { sendFly + sentHold + sentFade }
        public var toggleAnimation: Animation { .spring(duration: stateToggle, bounce: 0.1) }
    }

    public struct Opacities {
        public var idleAvatar: Double
        public var idleSaturation: Double
        public var disabled: Double
        public var secondaryControls: Double
    }

    public struct Materials {
        public var card: NSVisualEffectView.Material
        public var blending: NSVisualEffectView.BlendingMode
        public var forceDarkAppearance: Bool
    }

    /// Returns a copy with every metric and font size multiplied by `factor`.
    public func scaled(by factor: CGFloat) -> WalkieTheme {
        guard factor != 1 else { return self }
        var t = self
        var m = metrics
        m.canvasSize = CGSize(width: m.canvasSize.width * factor, height: m.canvasSize.height * factor)
        m.canvasPadding *= factor
        m.screenMargin *= factor
        m.avatarSize *= factor
        m.avatarSpacing *= factor
        m.avatarStrokeWidth *= factor
        m.clusterPadding *= factor
        m.cardCornerRadius *= factor
        m.pillCornerRadius *= factor
        m.controlCornerRadius *= factor
        m.cardPadding *= factor
        m.stackSpacing *= factor
        m.rowSpacing *= factor
        m.sectionSpacing *= factor
        m.cardWidth *= factor
        m.historyWidth *= factor
        m.historyMaxHeight *= factor
        m.timerBarHeight *= factor
        m.iconButtonSize *= factor
        m.shadowRadius *= factor
        m.suggestionRowHeight *= factor
        t.metrics = m
        var ty = typography
        ty.bodySize *= factor
        ty.captionSize *= factor
        ty.titleSize *= factor
        ty.avatarInitialsSize *= factor
        t.typography = ty
        return t
    }
}

// MARK: - Built-in themes

public extension WalkieTheme {
    /// Grounded, native macOS dark translucency. No neon, no badges.
    static let graphite = WalkieTheme(
        id: "graphite",
        name: "Graphite",
        colors: Colors(
            cardFill: Color(white: 0.10, opacity: 0.55),
            cardStroke: Color(white: 1.0, opacity: 0.08),
            textPrimary: Color(white: 0.96),
            textSecondary: Color(white: 0.72),
            textTertiary: Color(white: 0.50),
            accent: Color(red: 0.55, green: 0.66, blue: 0.86),
            mentionFill: Color(red: 0.55, green: 0.66, blue: 0.86, opacity: 0.14),
            mentionStroke: Color(red: 0.55, green: 0.66, blue: 0.86, opacity: 0.45),
            confirm: Color(red: 0.52, green: 0.76, blue: 0.60),
            danger: Color(red: 0.88, green: 0.50, blue: 0.47),
            timerTrack: Color(white: 1.0, opacity: 0.06),
            timerFill: Color(white: 1.0, opacity: 0.28),
            controlFill: Color(white: 1.0, opacity: 0.07),
            controlFillHover: Color(white: 1.0, opacity: 0.14),
            avatarPalette: [
                Color(red: 0.42, green: 0.50, blue: 0.62),
                Color(red: 0.52, green: 0.45, blue: 0.58),
                Color(red: 0.40, green: 0.56, blue: 0.52),
                Color(red: 0.60, green: 0.50, blue: 0.42),
                Color(red: 0.47, green: 0.55, blue: 0.42),
                Color(red: 0.58, green: 0.44, blue: 0.47),
            ],
            nameColors: [
                Color(red: 0.97, green: 0.69, blue: 0.75),
                Color(red: 0.62, green: 0.80, blue: 0.99),
                Color(red: 0.65, green: 0.84, blue: 0.65),
                Color(red: 0.95, green: 0.73, blue: 0.57),
                Color(red: 0.83, green: 0.73, blue: 0.96),
                Color(red: 0.51, green: 0.85, blue: 0.85),
                Color(red: 0.83, green: 0.79, blue: 0.53),
                Color(red: 0.93, green: 0.70, blue: 0.85),
            ],
            avatarText: Color(white: 0.97),
            avatarStroke: Color(white: 0.0, opacity: 0.35),
            overflowFill: Color(white: 0.28),
            shadow: Color(white: 0.0, opacity: 0.35)
        ),
        metrics: Metrics(
            canvasSize: CGSize(width: 360, height: 560),
            canvasPadding: 4,
            screenMargin: 10,
            avatarSize: 30,
            avatarSpacing: -6,
            avatarStrokeWidth: 1.5,
            clusterPadding: 5,
            cardCornerRadius: 12,
            pillCornerRadius: 20,
            controlCornerRadius: 7,
            cardPadding: 10,
            stackSpacing: 8,
            rowSpacing: 6,
            sectionSpacing: 12,
            cardWidth: 280,
            historyWidth: 320,
            historyMaxHeight: 340,
            timerBarHeight: 2,
            iconButtonSize: 22,
            hairline: 0.5,
            shadowRadius: 10,
            suggestionRowHeight: 24
        ),
        typography: Typography(
            bodySize: 13,
            captionSize: 11,
            titleSize: 12,
            avatarInitialsSize: 11,
            bodyWeight: .regular,
            emphasisWeight: .semibold
        ),
        motion: Motion(popIn: 0.28, popOut: 0.35, snap: 0.22, hover: 0.12, stateToggle: 0.25, sendFly: 0.12, sentHold: 0.25, sentFade: 0.15),
        opacity: Opacities(idleAvatar: 0.45, idleSaturation: 0.0, disabled: 0.4, secondaryControls: 0.7),
        materials: Materials(card: .hudWindow, blending: .behindWindow, forceDarkAppearance: true)
    )

    /// Default: beige paper and ink. Green is the only accent: the countdown
    /// and anything confirmed.
    static let paper: WalkieTheme = {
        let ink = Color(red: 0.16, green: 0.14, blue: 0.11)
        let green = Color(red: 0.11, green: 0.50, blue: 0.30)
        var t = WalkieTheme.graphite
        t.id = "paper"
        t.name = "Paper"
        t.colors.cardFill = Color(red: 0.945, green: 0.910, blue: 0.839)
        t.colors.cardStroke = ink.opacity(0.14)
        t.colors.textPrimary = ink
        t.colors.textSecondary = Color(red: 0.40, green: 0.36, blue: 0.29)
        t.colors.textTertiary = Color(red: 0.47, green: 0.42, blue: 0.34)
        t.colors.accent = ink
        t.colors.mentionFill = .clear
        t.colors.mentionStroke = ink.opacity(0.45)
        t.colors.confirm = green
        t.colors.onConfirm = .white
        t.colors.danger = Color(red: 0.74, green: 0.22, blue: 0.16)
        t.colors.timerTrack = .clear
        t.colors.timerFill = green
        t.colors.controlFill = ink.opacity(0.09)
        t.colors.controlFillHover = ink.opacity(0.15)
        // Each has at least 4.5:1 contrast on the paper.
        t.colors.nameColors = [
            Color(red: 0.59, green: 0.26, blue: 0.35),
            Color(red: 0.15, green: 0.40, blue: 0.63),
            Color(red: 0.20, green: 0.45, blue: 0.22),
            Color(red: 0.58, green: 0.31, blue: 0.07),
            Color(red: 0.45, green: 0.31, blue: 0.59),
            Color(red: 0.00, green: 0.46, blue: 0.47),
            Color(red: 0.45, green: 0.39, blue: 0.00),
            Color(red: 0.55, green: 0.28, blue: 0.47),
        ]
        t.colors.avatarStroke = t.colors.cardFill
        t.colors.overflowFill = Color(red: 0.86, green: 0.81, blue: 0.71)
        t.colors.shadow = Color(white: 0.0, opacity: 0.20)
        // Tall enough for a pinned message and the input bar above a full History.
        t.metrics.canvasSize.height = 700
        t.metrics.canvasPadding = 6
        t.metrics.cardCornerRadius = 10
        t.metrics.cardPadding = 14
        t.metrics.rowSpacing = 8
        t.metrics.timerBarHeight = 3
        t.metrics.hairline = 1
        t.materials.forceDarkAppearance = false
        return t
    }()

    /// Denser variant: same palette, smaller footprint. Shows that layout can
    /// change purely through tokens.
    static let compact: WalkieTheme = {
        var t = WalkieTheme.graphite.scaled(by: 0.85)
        t.id = "compact"
        t.name = "Compact"
        t.metrics.avatarSpacing = -7
        return t
    }()
}

/// Lookup for themes by id. Add new themes here; nothing else changes.
public enum ThemeRegistry {
    public static let all: [WalkieTheme] = [.paper, .graphite, .compact]

    public static func theme(id: String, scale: Double = 1) -> WalkieTheme {
        let base = all.first { $0.id == id } ?? .paper
        return base.scaled(by: CGFloat(scale))
    }
}

// MARK: - Environment

private struct WalkieThemeKey: EnvironmentKey {
    static let defaultValue: WalkieTheme = .paper
}

public extension EnvironmentValues {
    var walkieTheme: WalkieTheme {
        get { self[WalkieThemeKey.self] }
        set { self[WalkieThemeKey.self] = newValue }
    }
}

public extension WalkieTheme {
    /// Stable colour for a user id (String.hashValue is randomised per launch, so use djb2).
    func avatarColor(for userId: String) -> Color {
        var hash: UInt64 = 5381
        for byte in userId.utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        let palette = colors.avatarPalette
        return palette.isEmpty ? colors.overflowFill : palette[Int(hash % UInt64(palette.count))]
    }
}
