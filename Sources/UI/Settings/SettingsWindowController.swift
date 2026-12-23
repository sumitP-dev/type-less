import AppKit
import SwiftUI

/// Hosts SettingsView in a paper-coloured window.
@MainActor
final class SettingsWindowController {
    private let openHistory: () -> Void
    private let openWelcome: () -> Void
    private var window: NSWindow?

    init(openHistory: @escaping () -> Void, openWelcome: @escaping () -> Void) {
        self.openHistory = openHistory
        self.openWelcome = openWelcome
    }

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(openHistory: openHistory, openWelcome: openWelcome))
            let window = NSWindow(contentViewController: hosting)
            window.title = "type-less"
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.backgroundColor = TLColor.nsPaper
            window.appearance = NSAppearance(named: .aqua) // paper look is light-only, like Notype's onboarding
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 600, height: 800))
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
