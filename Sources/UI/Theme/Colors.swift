import AppKit
import SwiftUI

/// type-less palette, matching Notype: cream paper, warm ink, deep green accent.
enum TLColor {
    private static func rgb(_ hex: UInt32) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// Paper background, as on a letter. (#ECE7DC; website uses #EFEADF)
    static let paper = rgb(0xECE7DC)
    /// Panel: the same paper a shade deeper.
    static let panel = rgb(0xE2DCCF)
    /// Warm typewriter ink: main text.
    static let ink = rgb(0x2A2825)
    /// Muted secondary text.
    static let muted = rgb(0x6B6458)
    /// Faint text: ink at 42%.
    static let faint = ink.opacity(0.42)
    /// Lines and borders: ink at 14%.
    static let line = ink.opacity(0.14)
    /// Card fill: ink at 4% (8% when active).
    static let card = ink.opacity(0.04)
    static let cardActive = ink.opacity(0.08)

    /// Primary accent (buttons, links): #034F46 light, #4FB3A2 dark.
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x4F / 255, green: 0xB3 / 255, blue: 0xA2 / 255, alpha: 1)
            : NSColor(srgbRed: 0x03 / 255, green: 0x4F / 255, blue: 0x46 / 255, alpha: 1)
    })
    /// Accent hover: #0B6B5E.
    static let accentHover = rgb(0x0B6B5E)

    static let plum = rgb(0x5E224A)
    static let cream = rgb(0xFFFFEB)
    static let amber = rgb(0xF0AE39)
    static let blush = rgb(0xF4DCE2)

    static let nsPaper = NSColor(srgbRed: 0xEC / 255, green: 0xE7 / 255, blue: 0xDC / 255, alpha: 1)
}
