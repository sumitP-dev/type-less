import AppKit
import Combine

/// The menu-bar icon and menu. The icon changes with the pipeline phase.
@MainActor
final class MenuBarController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let pipeline: DictationPipeline
    private let openSettings: () -> Void
    private let openHistory: () -> Void
    private let openWelcome: () -> Void
    private let updates: UpdateChecker
    private let updateItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let updateSeparator = NSMenuItem.separator()
    private let languageItem = NSMenuItem(title: "Speaking Language", action: nil, keyEquivalent: "")
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let hintLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let pasteLastItem = NSMenuItem(title: "Paste Last Dictation", action: nil, keyEquivalent: "")
    private var cancellables = Set<AnyCancellable>()

    init(
        pipeline: DictationPipeline,
        updates: UpdateChecker,
        openSettings: @escaping () -> Void,
        openHistory: @escaping () -> Void,
        openWelcome: @escaping () -> Void
    ) {
        self.pipeline = pipeline
        self.updates = updates
        self.openSettings = openSettings
        self.openHistory = openHistory
        self.openWelcome = openWelcome
        super.init()
        buildMenu()
        updates.$available
            .receive(on: RunLoop.main)
            .sink { [weak self] update in self?.showUpdate(update) }
            .store(in: &cancellables)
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

        updateItem.target = self
        updateItem.action = #selector(openUpdatePage)
        updateItem.isHidden = true
        updateSeparator.isHidden = true
        menu.addItem(updateItem)
        menu.addItem(updateSeparator)

        statusLine.isEnabled = false
        menu.addItem(statusLine)
        hintLine.isEnabled = false
        menu.addItem(hintLine)
        updateHint()
        NotificationCenter.default.publisher(for: .typelessSettingsDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateHint()
                self?.updateLanguageMenu()
            }
            .store(in: &cancellables)
        menu.addItem(.separator())

        pasteLastItem.target = self
        pasteLastItem.action = #selector(pasteLast)
        pasteLastItem.isEnabled = false
        menu.addItem(pasteLastItem)

        languageItem.submenu = makeLanguageMenu()
        menu.addItem(languageItem)
        updateLanguageMenu()

        let history = NSMenuItem(title: "History…", action: #selector(showHistory), keyEquivalent: "y")
        history.target = self
        menu.addItem(history)

        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())

        let welcome = NSMenuItem(title: "Welcome Guide…", action: #selector(showWelcome), keyEquivalent: "")
        welcome.target = self
        menu.addItem(welcome)
        let checkUpdates = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        checkUpdates.target = self
        menu.addItem(checkUpdates)
        let about = NSMenuItem(title: "About type-less", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit type-less", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)

        statusItem.menu = menu
    }

    private func makeLanguageMenu() -> NSMenu {
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        func add(_ language: SpeechLanguage) {
            let item = NSMenuItem(title: language.displayName, action: #selector(chooseLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = language.code
            submenu.addItem(item)
        }
        add(.auto)
        add(.hinglish)
        submenu.addItem(.separator())
        SpeechLanguage.languages.forEach(add)
        return submenu
    }

    private func updateLanguageMenu() {
        let current = SpeechLanguage.resolve(AppSettings.load().language)
        languageItem.title = "Speaking Language: \(current.isAuto ? "Auto" : current.englishName)"
        for item in languageItem.submenu?.items ?? [] {
            item.state = (item.representedObject as? String) == current.code ? .on : .off
        }
    }

    @objc private func chooseLanguage(_ sender: NSMenuItem) {
        guard let code = sender.representedObject as? String else { return }
        var settings = AppSettings.load()
        settings.language = code
        settings.save() // posts typelessSettingsDidChange, which refreshes the checkmark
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

    @objc private func showWelcome() {
        openWelcome()
    }

    private func showUpdate(_ update: AvailableUpdate?) {
        updateItem.title = update.map { "Update available: version \($0.version)…" } ?? ""
        updateItem.isHidden = update == nil
        updateSeparator.isHidden = update == nil
    }

    @objc private func openUpdatePage() {
        NSWorkspace.shared.open(updates.available?.pageURL ?? UpdateChecker.releasesPage)
    }

    @objc private func checkForUpdates() {
        Task { [weak self] in
            guard let self else { return }
            let message = await self.updates.check()
            let alert = NSAlert()
            alert.messageText = self.updates.available == nil ? "type-less" : "A new version is available"
            alert.informativeText = message
            alert.icon = NSApp.applicationIconImage
            if self.updates.available != nil {
                alert.addButton(withTitle: "Open Download Page")
                alert.addButton(withTitle: "Later")
            }
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn, self.updates.available != nil {
                self.openUpdatePage()
            }
        }
    }

    @objc private func showAbout() {
        let credits = NSMutableAttributedString(
            string: "Talk instead of type. Free and open source under the MIT license.\n\n",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]
        )
        credits.append(NSAttributedString(
            string: "github.com/sumitP-dev/type-less",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .link: UpdateChecker.releasesPage.deletingLastPathComponent()]
        ))
        credits.append(NSAttributedString(
            string: "\n\nDesign inspired by Notype. Fonts: EB Garamond, Figtree, Special Elite.",
            attributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.tertiaryLabelColor]
        ))
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
