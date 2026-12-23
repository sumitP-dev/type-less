// Renders the type-less app icon (Inky on paper) to a 1024×1024 PNG.
// Built and run by `make icon`, together with the mascot and theme sources:
//   swiftc -parse-as-library scripts/render-icon.swift Sources/UI/Mascot/MascotView.swift Sources/UI/Theme/*.swift
import AppKit
import SwiftUI

@main
enum RenderIcon {
    @MainActor static func main() {
        guard CommandLine.arguments.count > 1 else {
            print("usage: render-icon <output.png>")
            exit(2)
        }
        let renderer = ImageRenderer(content: IconArt())
        renderer.scale = 1
        guard let cgImage = renderer.cgImage else {
            print("render failed")
            exit(1)
        }
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { exit(1) }
        do {
            try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        } catch {
            print("write failed: \(error.localizedDescription)")
            exit(1)
        }
    }
}

/// macOS icon grid: an 824-pt rounded square centred on a 1024-pt canvas, with a soft shadow.
struct IconArt: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0xF6 / 255, green: 0xF2 / 255, blue: 0xE8 / 255), TLColor.panel],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 185, style: .continuous)
                        .stroke(TLColor.ink.opacity(0.10), lineWidth: 4)
                )
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.28), radius: 22, y: 12)

            // A faint ruled line, like the page Inky writes on.
            Rectangle()
                .fill(TLColor.accent.opacity(0.22))
                .frame(width: 600, height: 6)
                .offset(y: 268)

            MascotView(mood: .listening, level: 0.55, size: 330, animated: false)
                .offset(y: 20)
        }
        .frame(width: 1024, height: 1024)
    }
}
