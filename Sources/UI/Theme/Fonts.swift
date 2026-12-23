import AppKit
import CoreText
import SwiftUI

/// type-less typefaces, matching Notype's typography. Bundled under Resources/Fonts:
/// - EB Garamond (SIL OFL 1.1): headings
/// - Figtree (SIL OFL 1.1): general interface text
/// - Special Elite (Apache 2.0): typewriter-style titles
/// - Courier New (ships with macOS): typewriter-style body text
enum TLFonts {
    static func register() {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts", isDirectory: true),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return
        }
        for url in files where url.pathExtension.lowercased() == "ttf" {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func available(_ postScriptName: String) -> Bool {
        NSFont(name: postScriptName, size: 12) != nil
    }

    static let typewriterFace = "SpecialElite-Regular"
}

extension Font {
    /// Figtree at the given size and weight, falling back to the system font.
    static func tlSans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .medium: name = "Figtree-Medium"
        case .semibold: name = "Figtree-SemiBold"
        case .bold, .heavy, .black: name = "Figtree-Bold"
        case .light, .thin, .ultraLight: name = "Figtree-Light"
        default: name = "Figtree-Regular"
        }
        return TLFonts.available(name) ? .custom(name, size: size) : .system(size: size, weight: weight)
    }

    /// EB Garamond at the given size, optionally italic, falling back to the system serif.
    static func tlSerif(_ size: CGFloat, italic: Bool = false, weight: Font.Weight = .regular) -> Font {
        let style: String
        switch (weight, italic) {
        case (.medium, false): style = "Medium"
        case (.medium, true): style = "MediumItalic"
        case (.semibold, false), (.bold, false): style = "SemiBold"
        case (.semibold, true), (.bold, true): style = "SemiBoldItalic"
        case (_, true): style = "Italic"
        default: style = "Regular"
        }
        let name = "EBGaramond-" + style
        if TLFonts.available(name) { return .custom(name, size: size) }
        let fallback = Font.system(size: size, weight: weight, design: .serif)
        return italic ? fallback.italic() : fallback
    }

    /// Typewriter body text (Courier New), bold for strong weights.
    static func tlRetro(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let bold: Set<Font.Weight> = [.semibold, .bold, .heavy, .black]
        return bold.contains(weight)
            ? .custom("Courier New", size: size).weight(.bold)
            : .custom("Courier New", size: size)
    }

    /// Typewriter titles (Special Elite), falling back to Courier New.
    static func tlRetroTitle(_ size: CGFloat) -> Font {
        .custom(TLFonts.available(TLFonts.typewriterFace) ? TLFonts.typewriterFace : "Courier New", size: size)
    }
}
