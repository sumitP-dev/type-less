import AppKit
import SwiftUI

/// Inky: type-less's listening companion. An ink drop with a cream face, drawn entirely with
/// SwiftUI shapes in the app palette (ink, cream, blush, amber). Original artwork.
struct MascotView: View {
    enum Mood: Equatable {
        case listening
        case thinking
        case happy
        case worried
        case resting
    }

    let mood: Mood
    /// Current voice level, 0…1. Drives the mouth, the stretch and the sound waves.
    let level: Double
    var size: CGFloat = 64
    /// False draws a still Inky (for the app icon and static places).
    var animated = true

    private var reduceMotion: Bool {
        !animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                if mood == .listening { soundWaves(t: t) }
                if mood == .thinking { thinkingDots(t: t) }
                character(t: t)
            }
            .frame(width: size * 1.9, height: size * 1.45)
        }
        .accessibilityElement()
        .accessibilityLabel(accessibilityText)
    }

    // MARK: - Character

    private func character(t: TimeInterval) -> some View {
        let voice = mood == .listening ? level : 0
        let bob = reduceMotion ? 0 : sin(t * (mood == .listening ? 3.2 : 1.8)) * size * 0.025
        let stretch = reduceMotion ? 1 : 1 + voice * 0.09
        let squash = reduceMotion ? 1 : 1 - voice * 0.04
        let happyHop = mood == .happy && !reduceMotion ? -abs(sin(t * 7)) * size * 0.06 : 0

        return ZStack {
            InkDrop()
                .fill(
                    LinearGradient(
                        colors: [TLColor.ink.opacity(0.88), TLColor.ink],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    InkDrop().stroke(mood == .worried ? TLColor.amber : TLColor.cream.opacity(0.26),
                                     lineWidth: mood == .worried ? 2 : 1)
                )
                // A soft highlight, like light on wet ink.
                .overlay(
                    Ellipse()
                        .fill(TLColor.cream.opacity(0.16))
                        .frame(width: size * 0.16, height: size * 0.26)
                        .rotationEffect(.degrees(-28))
                        .offset(x: -size * 0.22, y: -size * 0.02)
                )
            face(t: t, voice: voice)
                .offset(y: size * 0.14)
        }
        .frame(width: size, height: size * 1.12)
        .scaleEffect(x: squash, y: stretch, anchor: .bottom)
        .offset(y: bob + happyHop)
        .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
    }

    private func face(t: TimeInterval, voice: Double) -> some View {
        let eyeSpacing = size * 0.27
        return VStack(spacing: size * 0.07) {
            HStack(spacing: eyeSpacing - size * 0.2) {
                eye(t: t, mirrored: false)
                eye(t: t, mirrored: true)
            }
            .overlay(alignment: .bottom) {
                // Blush under the eyes.
                HStack(spacing: size * 0.42) {
                    Ellipse().fill(TLColor.blush.opacity(0.55)).frame(width: size * 0.13, height: size * 0.07)
                    Ellipse().fill(TLColor.blush.opacity(0.55)).frame(width: size * 0.13, height: size * 0.07)
                }
                .offset(y: size * 0.11)
            }
            mouth(voice: voice)
        }
    }

    @ViewBuilder
    private func eye(t: TimeInterval, mirrored: Bool) -> some View {
        let width = size * 0.2
        let height = size * 0.24
        switch mood {
        case .happy:
            // ^ ^ eyes
            HappyEye()
                .stroke(TLColor.cream, style: StrokeStyle(lineWidth: size * 0.05, lineCap: .round))
                .frame(width: width, height: height * 0.5)
                .frame(height: height)
        case .resting:
            Capsule()
                .fill(TLColor.cream)
                .frame(width: width, height: size * 0.04)
                .frame(height: height)
        default:
            let blinking = !reduceMotion && t.truncatingRemainder(dividingBy: 3.4) < 0.13
            let gaze = gazeOffset(t: t)
            ZStack {
                Ellipse().fill(TLColor.cream)
                Circle()
                    .fill(TLColor.ink)
                    .frame(width: width * 0.5)
                    .overlay(
                        Circle().fill(Color.white.opacity(0.9))
                            .frame(width: width * 0.16)
                            .offset(x: width * 0.08, y: -width * 0.08)
                    )
                    .offset(x: gaze.width * width, y: gaze.height * height)
            }
            .frame(width: width, height: height)
            .scaleEffect(y: blinking ? 0.1 : 1)
            .overlay(alignment: .top) {
                if mood == .worried {
                    Capsule()
                        .fill(TLColor.cream)
                        .frame(width: width * 0.9, height: size * 0.035)
                        .rotationEffect(.degrees(mirrored ? 16 : -16)) // inner ends raised = worried, not angry
                        .offset(y: -size * 0.07)
                }
            }
        }
    }

    private func gazeOffset(t: TimeInterval) -> CGSize {
        switch mood {
        case .thinking:
            // Looking up and drifting side to side while it thinks.
            return CGSize(width: reduceMotion ? 0.12 : sin(t * 1.6) * 0.16, height: -0.2)
        case .worried:
            return CGSize(width: 0, height: 0.12)
        default:
            return CGSize(width: 0, height: 0.04)
        }
    }

    @ViewBuilder
    private func mouth(voice: Double) -> some View {
        switch mood {
        case .listening:
            Capsule()
                .fill(TLColor.cream)
                .frame(width: size * (0.12 + voice * 0.06), height: size * (0.035 + voice * 0.13))
                .overlay(
                    Capsule().fill(TLColor.blush.opacity(0.8))
                        .frame(width: size * 0.07, height: size * 0.03 * voice)
                        .offset(y: size * 0.03 * voice)
                )
        case .thinking:
            Circle()
                .stroke(TLColor.cream, lineWidth: size * 0.03)
                .frame(width: size * 0.07)
        case .happy:
            Smile()
                .fill(TLColor.cream)
                .frame(width: size * 0.2, height: size * 0.09)
        case .worried:
            Wobble()
                .stroke(TLColor.cream, style: StrokeStyle(lineWidth: size * 0.03, lineCap: .round))
                .frame(width: size * 0.18, height: size * 0.05)
        case .resting:
            Capsule()
                .fill(TLColor.cream)
                .frame(width: size * 0.1, height: size * 0.03)
        }
    }

    // MARK: - Effects

    private func soundWaves(t: TimeInterval) -> some View {
        HStack(spacing: size * 0.95) {
            waveGroup(t: t, flipped: true)
            waveGroup(t: t, flipped: false)
        }
        .offset(y: size * 0.12)
    }

    private func waveGroup(t: TimeInterval, flipped: Bool) -> some View {
        HStack(spacing: size * 0.05) {
            ForEach(0..<3) { index in
                let ripple = reduceMotion ? 0.6 : (sin(t * 6 - Double(index) * 0.9) + 1) / 2
                let strength = min(1, 0.25 + level * 1.4) * (0.45 + ripple * 0.55)
                let fade = strength * (1 - Double(index) * 0.22)
                // Ink outline under a cream stroke, so the waves read on light and dark desktops.
                ZStack {
                    SoundArc()
                        .stroke(TLColor.ink.opacity(fade * 0.85),
                                style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round))
                    SoundArc()
                        .stroke(TLColor.cream.opacity(fade),
                                style: StrokeStyle(lineWidth: size * 0.035, lineCap: .round))
                }
                .frame(width: size * 0.09, height: size * (0.22 + Double(index) * 0.1))
            }
        }
        .scaleEffect(x: flipped ? -1 : 1, y: 1)
    }

    private func thinkingDots(t: TimeInterval) -> some View {
        HStack(spacing: size * 0.07) {
            ForEach(0..<3) { index in
                let rise = reduceMotion ? 0 : max(0, sin(t * 5 - Double(index) * 0.8)) * size * 0.08
                Circle()
                    .fill(TLColor.ink.opacity(0.85))
                    .overlay(Circle().stroke(TLColor.cream.opacity(0.6), lineWidth: 1))
                    .frame(width: size * 0.1)
                    .offset(y: -rise)
            }
        }
        .offset(x: size * 0.5, y: -size * 0.58)
    }

    private var accessibilityText: String {
        switch mood {
        case .listening: return "type-less is listening"
        case .thinking: return "type-less is working"
        case .happy: return "Done"
        case .worried: return "Something went wrong"
        case .resting: return "type-less"
        }
    }
}

// MARK: - Shapes

/// An ink drop: pointed top, round bottom.
struct InkDrop: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: w * 0.5, y: 0))
        path.addCurve(to: CGPoint(x: w, y: h * 0.62),
                      control1: CGPoint(x: w * 0.6, y: h * 0.16),
                      control2: CGPoint(x: w, y: h * 0.36))
        path.addCurve(to: CGPoint(x: w * 0.5, y: h),
                      control1: CGPoint(x: w, y: h * 0.86),
                      control2: CGPoint(x: w * 0.78, y: h))
        path.addCurve(to: CGPoint(x: 0, y: h * 0.62),
                      control1: CGPoint(x: w * 0.22, y: h),
                      control2: CGPoint(x: 0, y: h * 0.86))
        path.addCurve(to: CGPoint(x: w * 0.5, y: 0),
                      control1: CGPoint(x: 0, y: h * 0.36),
                      control2: CGPoint(x: w * 0.4, y: h * 0.16))
        path.closeSubpath()
        return path
    }
}

private struct HappyEye: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.6))
        return path
    }
}

private struct Smile: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.midX, y: rect.maxY * 1.9))
        path.closeSubpath()
        return path
    }
}

private struct Wobble: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.midY),
                      control1: CGPoint(x: rect.width * 0.33, y: rect.minY),
                      control2: CGPoint(x: rect.width * 0.66, y: rect.maxY))
        return path
    }
}

/// A ")" shaped sound arc.
private struct SoundArc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY), control: CGPoint(x: rect.maxX * 1.6, y: rect.midY))
        return path
    }
}
