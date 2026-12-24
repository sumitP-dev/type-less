import Foundation

// Dependency-free test runner: `make test`. Uses only synthetic data; never calls a live provider.

nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var passes = 0

func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #fileID, line: Int = #line) {
    if condition() {
        passes += 1
    } else {
        failures += 1
        print("FAIL \(file):\(line): \(message)")
    }
}

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", file: String = #fileID, line: Int = #line) {
    expect(actual == expected, "\(message) expected \(expected), got \(actual)", file: file, line: line)
}

@main
enum TestMain {
    static func main() {
        ShortcutTests.run()
        ProviderTests.run()
        SanitizerTests.run()
        SettingsTests.run()
        ClipboardRestorePolicyTests.run()
        RetryPolicyTests.run()
        NetworkErrorTests.run()
        CreditErrorTests.run()
        VocabularyTests.run()
        InsertionCoreTests.run()
        AudioLevelTests.run()
        Phase2SettingsTests.run()
        ProviderPresetTests.run()
        ContextRulesTests.run()
        EditModeTests.run()
        HistoryTests.run()
        VersionTests.run()
        UpdateCheckTests.run()
        KeyTesterTests.run()
        Phase4SettingsTests.run()
        LanguageTests.run()
        EngineRoutingTests.run()

        print("\(passes) passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
