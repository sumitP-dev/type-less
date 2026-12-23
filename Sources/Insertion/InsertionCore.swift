import Foundation

/// Pure decisions for direct (Accessibility) insertion. No AppKit, so it is unit-tested.
enum InsertionCore {
    enum Result: Equatable {
        /// The field now holds exactly the expected text.
        case inserted
        /// The field is provably unchanged: safe to fall back to pasting.
        case notInserted
        /// Something changed but not as expected: do NOT paste too, or the text could appear twice.
        case unverified
    }

    /// Native text controls we can write into. Password fields are never touched.
    static func isSupportedTextControl(role: String?, subrole: String?) -> Bool {
        guard subrole != "AXSecureTextField" else { return false }
        switch role {
        case "AXTextField", "AXTextArea", "AXComboBox": return true
        default: return false
        }
    }

    /// Web pages and Electron apps (Chrome, Slack, VS Code…) often acknowledge Accessibility writes
    /// without applying them, so anything inside an AXWebArea uses paste instead.
    static func isWebContent<Element>(
        of element: Element,
        parent: (Element) -> Element?,
        role: (Element) -> String?,
        maxDepth: Int = 32
    ) -> Bool {
        var current = parent(element)
        for _ in 0..<maxDepth {
            guard let node = current else { return false }
            if role(node) == "AXWebArea" { return true }
            current = parent(node)
        }
        return false
    }

    /// The field's value after inserting `text` over `selection` (UTF-16 range, as Accessibility reports it).
    /// Returns nil when the range doesn't fit the value.
    static func expectedValue(original: String, selection: NSRange, inserting text: String) -> String? {
        let ns = original as NSString
        let length = ns.length
        guard selection.location >= 0, selection.length >= 0,
              selection.location <= length, selection.length <= length - selection.location,
              !splitsSurrogatePair(ns, at: selection.location),
              !splitsSurrogatePair(ns, at: selection.location + selection.length) else {
            return nil
        }
        return ns.replacingCharacters(in: selection, with: text)
    }

    /// True when a UTF-16 offset falls between the two halves of an emoji or other astral character.
    private static func splitsSurrogatePair(_ string: NSString, at offset: Int) -> Bool {
        guard offset > 0, offset < string.length else { return false }
        return UTF16.isTrailSurrogate(string.character(at: offset))
            && UTF16.isLeadSurrogate(string.character(at: offset - 1))
    }

    /// Classifies a write by reading the field back. Compares UTF-16 so normalization can't hide changes.
    static func classify(original: String, expected: String, observed: String?) -> Result {
        guard let observed else { return .unverified }
        if observed.utf16.elementsEqual(expected.utf16) { return .inserted }
        if observed.utf16.elementsEqual(original.utf16) { return .notInserted }
        return .unverified
    }
}
