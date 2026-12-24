import AppKit
import Combine
import SwiftUI

/// Inky the mascot plus a small status pill, floating at the lower centre of the screen just above the Dock.
/// Appears as soon as you press the shortcut; never takes focus or clicks.
@MainActor
final class RecordingOverlayController {
    static let panelSize = NSSize(width: 420, height: 250)

    private let pipeline: DictationPipeline
    private let model: OverlayModel
    private var panel: NSPanel?
    private var previousPhase: DictationPipeline.Phase = .idle
    private var celebrateWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()

    init(pipeline: DictationPipeline) {
        self.pipeline = pipeline
        self.model = OverlayModel(pipeline: pipeline)
        model.triggerName = AppSettings.load().trigger.shortName

        pipeline.$phase.combineLatest(pipeline.$notice)
            .receive(on: RunLoop.main)
            .sink { [weak self] phase, notice in self?.update(phase: phase, notice: notice) }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .typelessSettingsDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.model.triggerName = AppSettings.load().trigger.shortName }
            .store(in: &cancellables)
    }

    private func update(phase: DictationPipeline.Phase, notice: String?) {
        defer { previousPhase = phase }
        let wasWorking = previousPhase == .transcribing || previousPhase == .cleaningUp

        switch phase {
        case .recording:
            cancelCelebration()
            model.mood = .listening
            show()
        case .transcribing, .cleaningUp:
            cancelCelebration()
            model.mood = .thinking
            show()
        case .error:
            cancelCelebration()
            model.mood = .worried
            show()
        case .idle:
            if let notice, !notice.isEmpty {
                cancelCelebration()
                model.mood = .resting
                show()
            } else if wasWorking {
                celebrate()
            } else if celebrateWork == nil {
                // Cancelled recording, or a notice/error that just cleared.
                hide()
            }
        }
    }

    /// A quick happy face after the text lands, then fade out.
    private func celebrate() {
        model.mood = .happy
        show()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.celebrateWork = nil
                if self.pipeline.phase == .idle && self.pipeline.notice == nil { self.hide() }
            }
        }
        celebrateWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    private func cancelCelebration() {
        celebrateWork?.cancel()
        celebrateWork = nil
    }

    private func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        guard !panel.isVisible || panel.alphaValue < 1 else { return }
        position(panel)
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            panel.animator().alphaValue = 1
        }
        model.entrance += 1
    }

    private func hide() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            panel.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                let stillIdle = self.pipeline.phase == .idle && self.pipeline.notice == nil && self.celebrateWork == nil
                if stillIdle { panel.orderOut(nil) }
            }
        })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: RecordingOverlayController.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        let hosting = NSHostingView(rootView: OverlayView(model: model))
        hosting.frame = panel.contentRect(forFrameRect: panel.frame)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        return panel
    }

    /// Lower centre of the screen the mouse is on, just above the Dock.
    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let screen else { return }
        let size = RecordingOverlayController.panelSize
        let visible = screen.visibleFrame // excludes the Dock and menu bar
        let origin = NSPoint(x: visible.midX - size.width / 2, y: visible.minY + 18)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }
}

/// State the overlay view reads, on top of the pipeline's published values.
@MainActor
final class OverlayModel: ObservableObject {
    @Published var triggerName = "Fn"
    @Published var mood: MascotView.Mood = .resting
    /// Bumped each time the overlay appears, to replay the pop-in.
    @Published var entrance = 0
    let pipeline: DictationPipeline

    init(pipeline: DictationPipeline) {
        self.pipeline = pipeline
    }
}

struct OverlayView: View {
    @ObservedObject var model: OverlayModel
    @ObservedObject private var pipeline: DictationPipeline
    @State private var popped = false

    init(model: OverlayModel) {
        self.model = model
        self.pipeline = model.pipeline
    }

    var body: some View {
        VStack(spacing: 4) {
            Spacer(minLength: 0)
            liveCaption
            MascotView(mood: model.mood, level: pipeline.levels.last ?? 0, size: 58)
                .scaleEffect(popped ? 1 : 0.4, anchor: .bottom)
                .opacity(popped ? 1 : 0)
            pill
                .opacity(popped ? 1 : 0)
                .offset(y: popped ? 0 : 6)
        }
        .frame(width: RecordingOverlayController.panelSize.width,
               height: RecordingOverlayController.panelSize.height,
               alignment: .bottom)
        .onChange(of: model.entrance) { _ in
            popped = false
            withAnimation(.spring(response: 0.35, dampingFraction: 0.62)) { popped = true }
        }
        .onAppear {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.62)) { popped = true }
        }
    }

    /// The words recognised so far (on-device engine), shown above Inky while you speak.
    @ViewBuilder
    private var liveCaption: some View {
        if pipeline.phase.isRecording, !pipeline.isEditing, let caption = OverlayView.captionTail(pipeline.liveText) {
            Text(caption)
                .font(.tlSans(13.5))
                .foregroundStyle(TLColor.ink)
                .lineLimit(2)
                .truncationMode(.head)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(TLColor.cream)
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                )
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(TLColor.ink.opacity(0.12)))
                .frame(maxWidth: RecordingOverlayController.panelSize.width - 40)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 4)
                .transition(.opacity)
                .animation(.easeOut(duration: 0.12), value: caption)
                .accessibilityLabel("Heard so far: \(caption)")
        }
    }

    /// The end of the live text, so the newest words are always visible.
    static func captionTail(_ text: String, limit: Int = 110) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.count > limit else { return trimmed }
        let tail = trimmed.suffix(limit)
        let start = tail.firstIndex(of: " ").map { tail.index(after: $0) } ?? tail.startIndex
        return "…" + tail[start...]
    }

    @ViewBuilder
    private var pill: some View {
        if let content = pillContent {
            HStack(spacing: 9) { content }
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(
                    Capsule().fill(TLColor.ink.opacity(0.94))
                        .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
                )
                .overlay(Capsule().stroke(TLColor.cream.opacity(0.1)))
                .frame(maxWidth: RecordingOverlayController.panelSize.width - 24)
                .fixedSize(horizontal: false, vertical: true)
                .animation(.easeOut(duration: 0.15), value: pipeline.phase)
        } else {
            // Keeps Inky at the same height when there's nothing to say.
            Color.clear.frame(height: 30)
        }
    }

    private var pillContent: AnyView? {
        switch pipeline.phase {
        case .recording(let mode):
            return AnyView(Group {
                MiniWaveform(levels: Array(pipeline.levels.suffix(14)))
                    .frame(width: 46, height: 14)
                Text(OverlayView.format(pipeline.elapsed))
                    .font(.tlRetro(12.5, .bold))
                    .foregroundStyle(TLColor.cream)
                    .monospacedDigit()
                if pipeline.isEditing {
                    Label("Editing selection", systemImage: "pencil")
                        .font(.tlSans(11, .semibold))
                        .foregroundStyle(TLColor.amber)
                        .lineLimit(1)
                } else if mode == .toggle {
                    Text("\(model.triggerName) to stop · Esc")
                        .font(.tlSans(11))
                        .foregroundStyle(TLColor.cream.opacity(0.6))
                        .lineLimit(1)
                }
            })
        case .transcribing, .cleaningUp:
            let label = pipeline.isEditing && pipeline.phase == .cleaningUp ? "Rewriting selection…" : pipeline.phase.label
            return AnyView(
                Text(label)
                    .font(.tlSans(12, .medium))
                    .foregroundStyle(TLColor.cream)
            )
        case .error(let message):
            return AnyView(Group {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(TLColor.amber)
                Text(message)
                    .font(.tlSans(12))
                    .foregroundStyle(TLColor.cream)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            })
        case .idle:
            guard let notice = pipeline.notice else { return nil }
            return AnyView(
                Text(notice)
                    .font(.tlSans(12))
                    .foregroundStyle(TLColor.cream)
                    .lineLimit(3)
            )
        }
    }

    static func format(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Tiny cream bars for the pill.
private struct MiniWaveform: View {
    let levels: [Double]

    var body: some View {
        HStack(alignment: .center, spacing: 1.5) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                Capsule()
                    .fill(TLColor.cream)
                    .frame(width: 1.8, height: max(2, 14 * CGFloat(level)))
            }
        }
        .animation(.linear(duration: 0.05), value: levels)
    }
}
