import AppKit
import ApplicationServices

/// Reads the frontmost app's name, window title, selected text and the text around the cursor
/// through Accessibility. Safe to call off the main thread; every call has a short timeout.
enum AppContextReader {
    private static let messagingTimeout: Float = 0.2

    /// Browsers built on Chromium that build their accessibility tree only when asked.
    private static let chromiumBrowsers = [
        "com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi",
        "org.chromium.Chromium", "company.thebrowser.Browser", "com.operasoftware.Opera"
    ]

    static func capture(includeNearbyText: Bool, includeSelection: Bool) -> AppContext {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier else { return .empty }

        var context = AppContext()
        context.appName = app.localizedName
        context.bundleID = app.bundleIdentifier
        guard AXIsProcessTrusted() else { return context }
        if ContextRules.isSensitive(bundleID: app.bundleIdentifier, subrole: nil) {
            context.isSensitive = true
            return context
        }
        guard includeNearbyText || includeSelection else { return context }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeout)
        enableWebAccessibility(appElement, app: app)

        if includeNearbyText, let window: AXUIElement = copy(appElement, kAXFocusedWindowAttribute) {
            context.windowTitle = copy(window, kAXTitleAttribute)
        }

        guard let focused: AXUIElement = copy(appElement, kAXFocusedUIElementAttribute) else { return context }
        AXUIElementSetMessagingTimeout(focused, messagingTimeout)
        let subrole: String? = copy(focused, kAXSubroleAttribute)
        if ContextRules.isSensitive(bundleID: app.bundleIdentifier, subrole: subrole) {
            context.isSensitive = true
            context.windowTitle = nil
            return context
        }

        if includeSelection, let selected: String = copy(focused, kAXSelectedTextAttribute) {
            context.selectedText = selected
        }
        if includeNearbyText, let range = selectedRange(of: focused) {
            let nearby = nearbyText(of: focused, around: range)
            context.textBeforeCursor = nearby.before
            context.textAfterCursor = nearby.after
        }
        return context
    }

    // MARK: - Helpers

    /// Reads only a slice around the cursor when the app supports it, so huge documents aren't copied.
    private static func nearbyText(of element: AXUIElement, around selection: NSRange) -> (before: String, after: String) {
        let start = max(0, selection.location - ContextRules.maxCharactersBefore - 8)
        let end = selection.location + selection.length + ContextRules.maxCharactersAfter + 8
        var slice = CFRange(location: start, length: end - start)
        if let count: Int = copy(element, kAXNumberOfCharactersAttribute) {
            slice.length = max(0, min(slice.length, count - start))
        }
        if let rangeValue = AXValueCreate(.cfRange, &slice) {
            var value: CFTypeRef?
            let status = AXUIElementCopyParameterizedAttributeValue(
                element, kAXStringForRangeParameterizedAttribute as CFString, rangeValue, &value
            )
            if status == .success, let text = value as? String {
                let local = NSRange(location: selection.location - start, length: selection.length)
                return ContextRules.window(around: local, in: text)
            }
        }
        // Fallback: the whole value, only when it's reasonably small.
        guard let full: String = copy(element, kAXValueAttribute), (full as NSString).length < 200_000 else {
            return ("", "")
        }
        return ContextRules.window(around: selection, in: full)
    }

    /// Chromium browsers and Electron apps (Slack, VS Code, Notion…) only expose text to
    /// Accessibility after a client opts in. Setting the flag is harmless and idempotent.
    private static func enableWebAccessibility(_ appElement: AXUIElement, app: NSRunningApplication) {
        let bundleID = app.bundleIdentifier ?? ""
        let isChromium = chromiumBrowsers.contains { bundleID == $0 || bundleID.hasPrefix($0 + ".") }
        let isElectron = app.bundleURL.map {
            FileManager.default.fileExists(
                atPath: $0.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path
            )
        } ?? false
        guard isChromium || isElectron else { return }
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        if isChromium {
            AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
    }

    private static func copy<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? T
    }

    private static func selectedRange(of element: AXUIElement) -> NSRange? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = value as! AXValue
        var range = CFRange()
        guard AXValueGetValue(axValue, .cfRange, &range) else { return nil }
        return NSRange(location: range.location, length: range.length)
    }
}
