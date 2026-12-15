import AppKit
import SwiftUI

// hardware-ui quiet form, after Dodo and nv. One typeface and warm greys.
// The one color is the red thread from a part to the selected item.

enum Theme {
    static let body = dyn(0xF3F3F1, 0x2E2E2C)
    /// The text pane, one step lighter than the outline.
    static let page = dyn(0xFBFBFA, 0x383835)
    static let ink = dyn(0x222220, 0xDEDDD7)
    static let soft = dyn(0x62625E, 0xA6A59E)
    /// The selected item.
    static let sel = dyn(0xE7E7E3, 0x393936)
    /// Buttons.
    static let key = dyn(0xFFFFFF, 0x3E3E3B)
    static let edge = dyn(0xDDDDD9, 0x4A4A46)
    /// Behind inline code.
    static let quiet = dyn(0xE2E2DD, 0x444441)

    /// The red thread, and nothing else.
    static let thread = dyn(0xC4213A, 0xF2707D)

    /// Akkurat is a paid font, so the repo can't carry it. Macs without it get the system font.
    static let akkurat = ["Akkurat-Regular", "Akkurat-Bold"].allSatisfy { NSFont(name: $0, size: 12) != nil }

    /// For everything around the notes.
    static func sans(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        (akkurat ? NSFont(name: weight == .regular ? "Akkurat-Regular" : "Akkurat-Bold", size: size) : nil)
            ?? .monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    /// The mono font's PostScript name before the weight, read at launch.
    /// `defaults write local.threads font NordwandMono` picks NordwandMono-Regular and its siblings.
    /// OpenMono ships in the bundle and stands in when the font is missing.
    static let monoFamily: String = {
        let name = UserDefaults.standard.string(forKey: "font") ?? ""
        return NSFont(name: name + "-Regular", size: 12) == nil ? "OpenMono" : name
    }()

    /// The mono font by PostScript name, so condensed widths never get picked.
    /// Foundries spell the middle weight SemiBold or Semibold. A missing weight falls back to Regular.
    static func mono(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        let faces = weight >= .bold ? ["Bold"] : weight >= .semibold ? ["SemiBold", "Semibold"] : []
        return (faces + ["Regular"]).lazy.compactMap { NSFont(name: monoFamily + "-" + $0, size: size) }.first
            ?? .monospacedSystemFont(ofSize: size, weight: weight)
    }

    private static func dyn(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { a in rgb(a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light) }
    }

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(_ ns: NSColor) { self.init(nsColor: ns) }
}

/// Akkurat sits high in its line box, so `drop` lowers it to center its capitals.
struct Sans {
    let font: Font, drop: CGFloat

    static func sans(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Sans {
        Sans(font: Font(Theme.sans(size, weight)), drop: Theme.akkurat ? size * 0.2 : 0)
    }
}

extension Text {
    func font(_ s: Sans) -> Text { s.drop == 0 ? font(s.font) : font(s.font).baselineOffset(-s.drop) }

    func ink(_ size: CGFloat = 13) -> Text { font(.sans(size)).foregroundStyle(Color(Theme.ink)) }
    func soft(_ size: CGFloat = 13) -> Text { font(.sans(size)).foregroundStyle(Color(Theme.soft)) }
}

extension View {
    /// For fields, which ignore a baseline offset.
    func font(_ s: Sans) -> some View { font(s.font).offset(y: s.drop / 2) }
}
