import Foundation

/// Picks how to put text into the focused app:
/// 1. Directly through Accessibility (native fields; clipboard untouched), when enabled.
/// 2. Otherwise, or if the field was provably unchanged, clipboard + Cmd+V.
final class TextInserter {
    enum Method: Equatable {
        case direct
        case paste
        /// The direct write changed the field unexpectedly; we did not paste, to avoid duplicates.
        case unverified
    }

    private let paster = ClipboardPaster()

    @discardableResult
    func insert(_ text: String, preferDirect: Bool) -> Method {
        if preferDirect, let result = AccessibilityInserter.insert(text) {
            switch result {
            case .inserted: return .direct
            case .unverified: return .unverified
            case .notInserted: break
            }
        }
        paster.insert(text)
        return .paste
    }

    /// Always pastes (used by "Paste Last Dictation").
    func paste(_ text: String) {
        paster.insert(text)
    }
}
