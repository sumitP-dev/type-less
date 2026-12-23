import AppKit
import Combine

/// The menu-bar icon and menu. The icon changes with the pipeline phase.
@MainActor
final class MenuBarController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let pipeline: DictationPipeline
    private let openSettings: () -> Void
    private let openHistory: () -> Void
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let hintLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let pasteLastItem = NSMenuItem(title: "Paste Last Dictation", action: nil, keyEquivalent: "")
    private var cancellables = Set<AnyCancellable>()

    init(pipeline: DictationPipeline, openSettings: @escaping () -> Void, openHistory: @escaping () -> Void) {
        self.pipeline = pipeline
        self.openSettings = openSettings
        self.openHistory = openHistory
        super.init()
        buildMenu()
        pipeline.$phase
            .receive(on: RunLoop.main)
            .sink { [weak self] phase in self?.render(phase) }
            .store(in: &cancellables)
        pipeline.$lastTranscript
            .receive(on: RunLoop.main)
            .sink { [weak self] text in self?.pasteLastItem.isEnabled = !(text ?? "").isEmpty }
            .store(in: &cancellables)
    }

    private func buildMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false

        statusLine.isEnabled = false
        menu.addItem(statusLine)
        hintLine.isEnabled = false
        menu.addItem(hintLine)
        updateHint()
        NotificationCenter.default.publisher(for: .typelessSettingsDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateHint() }
            .store(in: &cancellables)
        menu.addItem(.separator())

        pasteLastItem.target = self
        pasteLastItem.action = #selector(pasteLast)
        pasteLastItem.isEnabled = false
        menu.addItem(pasteLastItem)

        let history = NSMenuItem(title: "History…", action: #selector(showHistory), keyEquivalent: "y")
        history.target = self
        menu.addItem(history)

        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit type-less", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)

        statusItem.menu = menu
    }

    private func updateHint() {
        let key = AppSettings.load().trigger.shortName
        hintLine.title = "Hold \(key) to talk · \u{2318}+\(key) hands-free · Esc cancels"
    }

    private func render(_ phase: DictationPipeline.Phase) {
        statusLine.title = phase.label
        let symbol: String
        var tint: NSColor?
        switch phase {
        case .idle: symbol = "waveform"
        case .recording: symbol = "mic.fill"; tint = .systemRed
        case .transcribing, .cleaningUp: symbol = "ellipsis.circle"
        case .error: symbol = "exclamationmark.triangle"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "type-less: \(phase.label)")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.contentTintColor = tint
        statusItem.button?.toolTip = "type-less: \(phase.label)"
    }

    @objc private func pasteLast() {
        // Give the menu time to close so focus returns to the previous app.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            MainActor.assumeIsolated { self?.pipeline.pasteLastTranscript() }
        }
    }

    @objc private func showHistory() {
        openHistory()
    }

    @objc private func showSettings() {
        openSettings()
    }
}
