import AppKit

@main
enum TypeLessApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // menu-bar only, no Dock icon
        app.mainMenu = makeMainMenu()
        app.run()
    }

    /// Menu-bar apps have no visible menu bar, but text fields only get Cmd+X/C/V/A/Z
    /// through Edit menu items. This menu is never shown; it just makes those shortcuts work.
    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "Quit type-less", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        return main
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let pipeline = DictationPipeline()
    private let shortcutMonitor = ShortcutMonitor()
    private var menuBar: MenuBarController?
    private var overlay: RecordingOverlayController?
    private var settingsObserver: NSObjectProtocol?
    private var settingsWindow: SettingsWindowController?
    private let historyStore = HistoryStore()
    private lazy var historyWindow = HistoryWindowController(store: historyStore)
    private lazy var welcomeWindow = WelcomeWindowController(onFinish: { [weak self] in
        self?.startShortcutMonitorWhenAllowed()
    })
    private let updates = UpdateChecker()
    private var monitorRetryTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        TLFonts.register()
        let settings = AppSettings.load()
        KeychainStore.migrateLegacyKey(to: settings.provider.keyAccount)
        pipeline.history = historyStore

        menuBar = MenuBarController(
            pipeline: pipeline,
            updates: updates,
            openSettings: { [weak self] in self?.showSettings() },
            openHistory: { [weak self] in self?.historyWindow.show() },
            openWelcome: { [weak self] in self?.welcomeWindow.show() }
        )
        overlay = RecordingOverlayController(pipeline: pipeline)
        pipeline.onNeedsSetup = { [weak self] in self?.showSettings() }
        pipeline.onRecordingEndedByApp = { [weak self] in self?.shortcutMonitor.resetState() }

        shortcutMonitor.configure(trigger: AppSettings.load().trigger)
        shortcutMonitor.onAction = { [weak self] action in
            // The event tap runs on the main run loop.
            MainActor.assumeIsolated { self?.pipeline.handle(action) }
        }
        settingsObserver = NotificationCenter.default.addObserver(
            forName: .typelessSettingsDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.shortcutMonitor.configure(trigger: AppSettings.load().trigger)
                self?.updates.start()
            }
        }
        startShortcutMonitorWhenAllowed()
        updates.start()

        // Learn what this Mac can do on its own before deciding whether a key is needed.
        Task { @MainActor in
            await OnDeviceSupport.shared.refresh()
            self.showSetupIfNeeded()
        }
    }

    /// True when dictation can work: on this Mac, or through a provider with a key.
    static func canDictate(_ settings: AppSettings) -> Bool {
        let plan = EngineRouting.speechPlan(
            language: SpeechLanguage.resolve(settings.language), choice: settings.speechEngine,
            capabilities: OnDeviceSupport.shared.capabilities, systemLocale: Locale.current.identifier
        )
        return plan.isOnDevice || DictationPipeline.hasProvider(settings)
    }

    private func showSetupIfNeeded() {
        let settings = AppSettings.load()
        let ready = AppDelegate.canDictate(settings) && PermissionsService.allGranted
        if !settings.hasCompletedOnboarding && ready {
            // Set up before the welcome guide existed: don't make them do it again.
            var updated = settings
            updated.hasCompletedOnboarding = true
            updated.save()
        } else if !settings.hasCompletedOnboarding {
            welcomeWindow.show()
        } else if !ready {
            showSettings()
        }
    }

    /// Opening type-less while it's already running (Finder, Spotlight, `open`) shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        shortcutMonitor.stop()
    }

    /// The keyboard tap needs Accessibility. Until it is granted, keep retrying quietly.
    private func startShortcutMonitorWhenAllowed() {
        if monitorRetryTimer?.isValid == true { return }
        if tryStartShortcutMonitor() { return }
        monitorRetryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                if self?.tryStartShortcutMonitor() ?? true { timer.invalidate() }
            }
        }
    }

    private func tryStartShortcutMonitor() -> Bool {
        if shortcutMonitor.isRunning { return true }
        guard PermissionsService.accessibility == .granted else { return false }
        do {
            try shortcutMonitor.start()
            return true
        } catch {
            return false
        }
    }

    private func showSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(
                openHistory: { [weak self] in self?.historyWindow.show() },
                openWelcome: { [weak self] in self?.welcomeWindow.show() }
            )
        }
        settingsWindow?.show()
    }
}
