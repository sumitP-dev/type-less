import Foundation

enum SanitizerTests {
    static func run() {
        expectEqual(TranscriptSanitizer.cleanedOutput("  Hello, world.  "), "Hello, world.")
        expectEqual(TranscriptSanitizer.cleanedOutput("EMPTY"), "")
        expectEqual(TranscriptSanitizer.cleanedOutput("empty\n"), "")
        expectEqual(TranscriptSanitizer.cleanedOutput("<think>planning</think>Final text."), "Final text.")
        expectEqual(TranscriptSanitizer.cleanedOutput("\"Wrapped in quotes.\""), "Wrapped in quotes.")
        expectEqual(TranscriptSanitizer.cleanedOutput("\u{201C}Curly.\u{201D}"), "Curly.")
        // Quotes inside the text are kept.
        expectEqual(TranscriptSanitizer.cleanedOutput("\"A\" and \"B\""), "\"A\" and \"B\"")
        // A sentence that merely contains the word stays.
        expectEqual(TranscriptSanitizer.cleanedOutput("The box is empty."), "The box is empty.")
    }
}

enum SettingsTests {
    static func run() {
        let suite = "typeless.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            expect(false, "could not create defaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        let fresh = AppSettings.load(from: defaults)
        expectEqual(fresh, AppSettings(), "defaults when empty")
        expect(fresh.cleanupEnabled, "cleanup on by default")

        var changed = AppSettings()
        changed.baseURL = " http://localhost:1234/v1 "
        changed.cleanupEnabled = false
        changed.language = "en"
        changed.save(to: defaults)

        let loaded = AppSettings.load(from: defaults)
        expectEqual(loaded.baseURL, "http://localhost:1234/v1", "trimmed")
        expectEqual(loaded.cleanupEnabled, false)
        expectEqual(loaded.language, "en")

        defaults.set("   ", forKey: "transcriptionModel")
        expectEqual(AppSettings.load(from: defaults).transcriptionModel, AppSettings.defaultTranscriptionModel,
                    "blank model falls back to default")
    }
}

enum ClipboardRestorePolicyTests {
    static func run() {
        expect(ClipboardRestorePolicy.shouldRestore(
            currentChangeCount: 5, expectedChangeCount: 5, currentString: "dictation", writtenText: "dictation"
        ), "untouched clipboard is restored")
        expect(ClipboardRestorePolicy.shouldRestore(
            currentChangeCount: 6, expectedChangeCount: 5, currentString: "dictation", writtenText: "dictation"
        ), "background changeCount bump still restores")
        expect(!ClipboardRestorePolicy.shouldRestore(
            currentChangeCount: 6, expectedChangeCount: 5, currentString: "user copied this", writtenText: "dictation"
        ), "a new user copy is never overwritten")
    }
}
