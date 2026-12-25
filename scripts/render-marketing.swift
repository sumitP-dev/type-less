// Renders the social preview card and Inky images for the website, from the app's own drawing code.
// Run with `make marketing`. Outputs go to docs/assets/ and are committed.
import AppKit
import CoreText
import SwiftUI

@main
enum RenderMarketing {
    @MainActor static func main() {
        guard CommandLine.arguments.count > 2 else {
            print("usage: render-marketing <fonts-dir> <output-dir>")
            exit(2)
        }
        registerFonts(in: URL(fileURLWithPath: CommandLine.arguments[1]))
        let out = URL(fileURLWithPath: CommandLine.arguments[2])

        save(SocialCard(), scale: 1, to: out.appendingPathComponent("social-preview.png"))
        for (name, mood, level) in [("listening", MascotView.Mood.listening, 0.6),
                                    ("happy", .happy, 0.0),
                                    ("thinking", .thinking, 0.0),
                                    ("resting", .resting, 0.0)] {
            let inky = MascotView(mood: mood, level: level, size: 150, animated: false)
                .frame(width: 300, height: 220)
            save(inky, scale: 2, to: out.appendingPathComponent("inky-\(name).png"))
        }
    }

    static func registerFonts(in dir: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension.lowercased() == "ttf" {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    @MainActor static func save<V: View>(_ view: V, scale: CGFloat, to url: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            print("render failed: \(url.lastPathComponent)")
            exit(1)
        }
        do {
            try png.write(to: url)
            print("wrote \(url.lastPathComponent) (\(image.width)×\(image.height))")
        } catch {
            print("write failed: \(error.localizedDescription)")
            exit(1)
        }
    }
}

/// 1280×640, GitHub's social preview size. Text stays inside the 40-pt safe margin.
struct SocialCard: View {
    var body: some View {
        ZStack {
            TLColor.paper
            // Faint ruled lines, like a notebook page.
            VStack(spacing: 46) {
                ForEach(0..<14, id: \.self) { _ in
                    Rectangle().fill(TLColor.ink.opacity(0.045)).frame(height: 1)
                }
            }
            HStack(spacing: 0) {
                scene
                    .frame(width: 560)
                copy
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 70)
        }
        .frame(width: 1280, height: 640)
    }

    /// Inky listening, with the live caption and the status pill, as on screen.
    private var scene: some View {
        VStack(spacing: 14) {
            Text("Can we move tomorrow\u{2019}s call to 5 pm?")
                .font(.tlSans(25))
                .foregroundStyle(TLColor.ink)
                .padding(.horizontal, 24)
                .padding(.vertical, 15)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(TLColor.cream)
                        .shadow(color: .black.opacity(0.14), radius: 14, y: 5)
                )
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(TLColor.ink.opacity(0.1)))
            MascotView(mood: .listening, level: 0.65, size: 170, animated: false)
                .frame(height: 220)
            HStack(spacing: 14) {
                HStack(alignment: .center, spacing: 4) {
                    ForEach(Array([0.3, 0.6, 0.9, 0.5, 0.75, 1.0, 0.45, 0.7, 0.35, 0.55].enumerated()), id: \.offset) { _, level in
                        Capsule().fill(TLColor.cream).frame(width: 4, height: 30 * level)
                    }
                }
                Text("0:04").font(.tlRetro(22, .bold)).foregroundStyle(TLColor.cream)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 13)
            .background(Capsule().fill(TLColor.ink.opacity(0.95)).shadow(color: .black.opacity(0.22), radius: 10, y: 4))
        }
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("type-less")
                .font(.tlRetroTitle(92))
                .foregroundStyle(TLColor.ink)
            Text("Talk instead of type.")
                .font(.tlSerif(50, italic: true))
                .foregroundStyle(TLColor.accent)
            Text("Free voice dictation for Mac. Hold Fn, speak, and clean text appears in any app.")
                .font(.tlSans(27))
                .foregroundStyle(TLColor.muted)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(4)
            HStack(spacing: 12) {
                badge("On-device")
                badge("60+ languages")
                badge("Open source")
            }
            .padding(.top, 8)
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.tlSans(20, .semibold))
            .foregroundStyle(TLColor.accent)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .overlay(Capsule().stroke(TLColor.accent, lineWidth: 2))
    }
}
