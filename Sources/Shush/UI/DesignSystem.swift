import AppKit
import CoreText
import SwiftUI

/// The design system for Shush: the Tamer Solieman Design System's colours, type and spacing,
/// as drawn in `docs/redesign`.
///
/// Every value a view needs lives here; components never declare their own colors, sizes,
/// radii or durations.
enum DS {

    // MARK: - Color

    /// Light/dark pairs from `docs/redesign/assets/colors.css`. Resolved per appearance, so
    /// every token follows whatever the window is drawing in, including an override from
    /// `Settings.appearance`.
    enum Color {
        /// The canvas behind cards.
        static let background = face(light: 0xF7F8F9, dark: 0x14181B)
        /// Cards, fields, sheets and the floating bar.
        static let surface = face(light: 0xFFFFFF, dark: 0x1D2328)
        /// Chips, tracks and the selected nav row.
        static let raised = face(light: 0xE8ECEF, dark: 0x262E34)
        static let sidebarBackground = face(light: 0xFFFFFF, dark: 0x1D2328)

        static let textPrimary = face(light: 0x14181B, dark: 0xF7F8F9)
        static let textSecondary = face(light: 0x5A6873, dark: 0xC7D0D6)
        static let textTertiary = face(light: 0x687687, dark: 0xA3B0B9)
        static let textOnAccent = face(light: 0xFFFFFF, dark: 0x14181B)

        /// Card edges and dividers.
        static let border = face(light: 0xE8ECEF, dark: 0x3A444C)
        /// Fields and outlined buttons.
        static let borderStrong = face(light: 0xC7D0D6, dark: 0x5A6873)

        static let primary = face(light: 0x2E739E, dark: 0x3B8FC4)
        /// A just-saved row and the update notice.
        static let primaryLight = face(light: 0xEAF4FB, dark: 0x142F3F)
        /// Amber: section titles, the Arabic name, the current month.
        static let accent = face(light: 0xB97B28, dark: 0xD99A3E)

        static let danger = SwiftUI.Color(hex: 0xC94F44)
        static let warning = accent

        /// The streak grid, from a quiet day to a busy one.
        static let streakLow = face(light: 0xCFE6F5, dark: 0x142F3F)
        static let streakMiddle = face(light: 0x7FBFE0, dark: 0x235A7D)

        /// The colours of one Dashboard stat card: an accent for its wash and edges, and the
        /// shade of it that the big number is read in.
        struct Tint {
            let accent: SwiftUI.Color
            let number: SwiftUI.Color
        }

        static let wordsTint = tint(0x2E739E, light: 0x235A7D, dark: 0x9FD0EA)
        static let speedTint = tint(0xD99A3E, light: 0x8A5A1C, dark: 0xF0C987)
        static let timeTint = tint(0x3F9D6D, light: 0x2B6E4C, dark: 0x8FD3B0)
        static let streakTint = tint(0x3B8FC4, light: 0x20638F, dark: 0xB5DCF2)
        static let correctionTint = tint(0x6A5FB0, light: 0x4D4389, dark: 0xC2BBEE)

        private static func tint(_ accent: UInt32, light: UInt32, dark: UInt32) -> Tint {
            Tint(accent: SwiftUI.Color(hex: accent), number: face(light: light, dark: dark))
        }

        private static func face(light: UInt32, dark: UInt32) -> SwiftUI.Color {
            SwiftUI.Color(nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                return NSColor(hex: isDark ? dark : light)
            })
        }
    }

    // MARK: - Type

    /// Tajawal, which covers both Latin and Arabic. The app loads it through
    /// `ATSApplicationFontsPath`; it has no semibold, so bold stands in.
    enum Font {
        static func regular(_ size: CGFloat) -> SwiftUI.Font { .custom("Tajawal-Regular", fixedSize: size) }
        static func medium(_ size: CGFloat) -> SwiftUI.Font { .custom("Tajawal-Medium", fixedSize: size) }
        static func bold(_ size: CGFloat) -> SwiftUI.Font { .custom("Tajawal-Bold", fixedSize: size) }
        static func heavy(_ size: CGFloat) -> SwiftUI.Font { .custom("Tajawal-ExtraBold", fixedSize: size) }

        static let logo = heavy(18)
        static let pageTitle = heavy(23)
        static let sheetTitle = heavy(20)
        static let navLabel = medium(14)
        static let navSelected = bold(14)
        static let sectionHeader = bold(12)
        static let cardTitle = bold(14)
        static let label = medium(14)
        static let body = regular(14)
        static let value = regular(14)
        static let meta = regular(12)
        static let button = bold(13)
        /// The small panel over selected text.
        static let popupTab = bold(11)
        static let popupBody = regular(13)
        static let metricValue = heavy(28)

        static let counter = SwiftUI.Font.system(size: 14, design: .monospaced).monospacedDigit()

        /// For AppKit, which the status menu needs.
        static func menu(bold: Bool = false) -> NSFont {
            NSFont(name: bold ? "Tajawal-Bold" : "Tajawal-Regular", size: 14) ?? .menuFont(ofSize: 0)
        }
    }

    // MARK: - Spacing

    enum Space {
        static let hair: CGFloat = 2
        static let tight: CGFloat = 4
        static let snug: CGFloat = 8
        static let base: CGFloat = 12
        static let roomy: CGFloat = 16
        static let wide: CGFloat = 20
        static let section: CGFloat = 24
        static let panel: CGFloat = 32
    }

    // MARK: - Radius

    enum Radius {
        static let chip: CGFloat = 6
        static let control: CGFloat = 10
        static let card: CGFloat = 16
        static let hud: CGFloat = 22
        static let pill: CGFloat = 999
    }

    // MARK: - Border

    enum Border {
        static let hairline: CGFloat = 1
    }

    // MARK: - Motion

    enum Motion {
        static let fast = Animation.easeOut(duration: 0.12)
        static let base = Animation.easeInOut(duration: 0.18)
    }
}

private extension SwiftUI.Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

// MARK: - Cards and buttons

extension View {
    /// A bordered card, the container everything on a page sits in.
    func card(fill: SwiftUI.Color = DS.Color.surface, radius: CGFloat = DS.Radius.card) -> some View {
        background(fill, in: .rect(cornerRadius: radius))
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(DS.Color.border, lineWidth: DS.Border.hairline)
            )
    }

    /// The root of a window, sheet or floating panel: Tajawal for anything without its own font.
    func shushText() -> some View {
        font(DS.Font.body).foregroundStyle(DS.Color.textPrimary)
    }

    /// Applies typography, theme, interface direction and locale at the root of every window,
    /// sheet and floating panel so switching theme or language updates every surface at once.
    @MainActor
    func shushEnvironment(_ settings: Settings = .shared) -> some View {
        shushText()
            .preferredColorScheme(settings.appearance.colorScheme)
            .environment(\.layoutDirection, settings.appLanguage.layoutDirection)
            .environment(\.locale, settings.appLanguage.locale)
    }
}

/// The buttons of the design: filled blue, outlined, and bare blue text.
struct ShushButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, link, destructive }

    let kind: Kind
    var height: CGFloat = 34

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, kind: kind, height: height)
    }

    private struct Face: View {
        let configuration: Configuration
        let kind: Kind
        let height: CGFloat
        @Environment(\.isEnabled) private var isEnabled

        private var foreground: SwiftUI.Color {
            switch kind {
            case .primary: DS.Color.textOnAccent
            case .secondary: DS.Color.textPrimary
            case .link: DS.Color.primary
            case .destructive: DS.Color.danger
            }
        }

        private var isBare: Bool { kind == .link || kind == .destructive }

        var body: some View {
            configuration.label
                .font(DS.Font.button)
                .foregroundStyle(foreground)
                .lineLimit(1)
                .padding(.horizontal, isBare ? 0 : DS.Space.roomy)
                .frame(height: isBare ? nil : height)
                .background(
                    kind == .primary ? DS.Color.primary : .clear, in: .rect(cornerRadius: DS.Radius.control))
                .overlay {
                    if kind == .secondary {
                        RoundedRectangle(cornerRadius: DS.Radius.control)
                            .strokeBorder(DS.Color.borderStrong, lineWidth: DS.Border.hairline)
                    }
                }
                .contentShape(Rectangle())
                .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.5)
        }
    }
}

extension ButtonStyle where Self == ShushButtonStyle {
    static var shushPrimary: ShushButtonStyle { ShushButtonStyle(kind: .primary) }
    static var shushSecondary: ShushButtonStyle { ShushButtonStyle(kind: .secondary) }
    static var shushLink: ShushButtonStyle { ShushButtonStyle(kind: .link) }
    static var shushDestructive: ShushButtonStyle { ShushButtonStyle(kind: .destructive) }
}

// MARK: - Brand

/// The pictures that ship with the app, each read from disk once.
@MainActor
enum BrandImage {
    private static var cache: [String: NSImage] = [:]

    /// - Parameter name: a file in `Resources/Mark`, without `.svg`.
    static func named(_ name: String) -> NSImage? {
        if let image = cache[name] { return image }
        guard let url = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "Mark")
            ?? developmentResources?.appendingPathComponent("Mark/\(name).svg"),
            let image = NSImage(contentsOf: url)
        else { return nil }
        cache[name] = image
        return image
    }

    /// Set by the screen tests, which run outside an app bundle.
    static var developmentResources: URL?
}

/// The two tone mark.
struct BrandMark: View {
    var body: some View {
        if let image = BrandImage.named("mark-two-tone") {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "waveform")
        }
    }
}

/// The mark on its white tile, as on the app icon. White in both appearances.
struct BrandTile: View {
    let size: CGFloat

    var body: some View {
        BrandMark()
            .frame(width: size * 0.72, height: size * 0.72)
            .frame(width: size, height: size)
            .background(SwiftUI.Color.white, in: .rect(cornerRadius: size * 0.225))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.225)
                    .strokeBorder(DS.Color.borderStrong, lineWidth: DS.Border.hairline)
            )
    }
}

/// Menu bar glyph — a template image so AppKit tints it to match the menu bar.
@MainActor
enum StatusBarIcon {
    static var image: NSImage? {
        guard let image = BrandImage.named("mark-mono")?.copy() as? NSImage else { return nil }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }
}

extension String {
    /// Whether this reads right to left: it opens with an Arabic or Hebrew word, or most of its
    /// words are, as in "Jira مش شغال".
    var isRightToLeft: Bool {
        var rightToLeft = 0
        var leftToRight = 0
        for word in split(whereSeparator: \.isWhitespace) {
            guard let letter = word.unicodeScalars.first(where: \.properties.isAlphabetic) else { continue }
            if (0x0590...0x08FF).contains(letter.value) || (0xFB1D...0xFEFF).contains(letter.value) {
                if leftToRight == 0 { return true }
                rightToLeft += 1
            } else {
                leftToRight += 1
            }
        }
        return rightToLeft > leftToRight
    }
}

extension View {
    /// Lays text out the way `text` reads: leading is the right edge for Arabic, and its words
    /// keep their order even when it opens with a Latin one.
    func readingDirection(of text: String) -> some View {
        environment(\.layoutDirection, text.isRightToLeft ? .rightToLeft : .leftToRight)
            .writingDirection(strategy: .layoutBased)
    }
}
