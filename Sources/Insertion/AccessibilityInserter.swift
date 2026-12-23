import AppKit
import ApplicationServices

/// Types text straight into the focused native text field through the Accessibility API,
/// without touching the clipboard. Returns nil when the field isn't eligible (caller pastes instead).
enum AccessibilityInserter {
    /// Keep Accessibility calls short so a hung app can't freeze type-less.
    private static let messagingTimeout: Float = 0.25

    static func insert(_ text: String) -> InsertionCore.Result? {
        guard AXIsProcessTrusted() else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, messagingTimeout)

        guard let focused: AXUIElement = copy(system, kAXFocusedUIElementAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(focused, messagingTimeout)

        let role: String? = copy(focused, kAXRoleAttribute)
        let subrole: String? = copy(focused, kAXSubroleAttribute)
        guard InsertionCore.isSupportedTextControl(role: role, subrole: subrole) else { return nil }
        guard !InsertionCore.isWebContent(
            of: focused,
            parent: { copy($0, kAXParentAttribute) },
            role: { copy($0, kAXRoleAttribute) }
        ) else { return nil }

        guard let original: String = copy(focused, kAXValueAttribute),
              let selection = selectedRange(of: focused),
              let expected = InsertionCore.expectedValue(original: original, selection: selection, inserting: text)
        else { return nil }

        // Setting the selected text replaces the selection, or inserts at the cursor when nothing is selected.
        AXUIElementSetAttributeValue(focused, kAXSelectedTextAttribute as CFString, text as CFTypeRef)

        let observed: String? = copy(focused, kAXValueAttribute)
        let result = InsertionCore.classify(original: original, expected: expected, observed: observed)
        if result == .inserted {
            var caret = CFRange(location: selection.location + (text as NSString).length, length: 0)
            if let value = AXValueCreate(.cfRange, &caret) {
                AXUIElementSetAttributeValue(focused, kAXSelectedTextRangeAttribute as CFString, value)
            }
        }
        return result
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
