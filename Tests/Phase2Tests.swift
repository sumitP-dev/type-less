import Foundation

enum RetryPolicyTests {
    static func run() {
        let policy = RetryPolicy()
        let rateLimited = ProviderError.http(status: 429, message: "")
        let serverError = ProviderError.http(status: 503, message: "")
        let dropped = ProviderError.http(status: -1005, message: "")
        let badKey = ProviderError.http(status: 401, message: "")

        expectEqual(policy.delayBeforeRetry(after: rateLimited, attempt: 0), 1.5)
        expectEqual(policy.delayBeforeRetry(after: serverError, attempt: 0), 0.6)
        expectEqual(policy.delayBeforeRetry(after: dropped, attempt: 0), 0.6)
        expectEqual(policy.delayBeforeRetry(after: serverError, attempt: 1), nil, "only one retry")
        expectEqual(policy.delayBeforeRetry(after: badKey, attempt: 0), nil, "bad key not retried")
        expectEqual(policy.delayBeforeRetry(after: .timedOut, attempt: 0), nil, "timeout not retried")
        expectEqual(policy.delayBeforeRetry(after: .offline, attempt: 0), nil, "offline not retried")
    }
}

enum NetworkErrorTests {
    static func run() {
        expectEqual(APIClient.providerError(for: URLError(.timedOut), host: "h"), .timedOut)
        expectEqual(APIClient.providerError(for: URLError(.notConnectedToInternet), host: "h"), .offline)
        expectEqual(APIClient.providerError(for: URLError(.cannotConnectToHost), host: "localhost"),
                    .cannotReachHost("localhost"))
        expect(ProviderError.cannotReachHost("localhost").localizedDescription.contains("localhost"), "names host")
        if case .http(let status, _) = APIClient.providerError(for: URLError(.networkConnectionLost), host: nil) {
            expectEqual(status, -1005, "dropped connection is retryable")
        } else {
            expect(false, "dropped connection maps to http(-1005)")
        }
    }
}

enum CreditErrorTests {
    static func run() {
        let quota = Data(#"{"error":{"type":"insufficient_quota","code":"credit_balance_exhausted"}}"#.utf8)
        expectEqual(APIClient.providerError(status: 429, body: quota, host: "api.example.test"),
                    .noCredit("api.example.test"), "429 + insufficient_quota is no credit")
        expectEqual(RetryPolicy().delayBeforeRetry(after: .noCredit("h"), attempt: 0), nil, "no-credit not retried")

        let limited = Data(#"{"error":{"type":"requests","code":"rate_limit_exceeded"}}"#.utf8)
        if case .http(let status, _) = APIClient.providerError(status: 429, body: limited, host: "h") {
            expectEqual(status, 429, "real rate limit stays 429 (and is retried)")
        } else {
            expect(false, "rate limit maps to http(429)")
        }
        expectEqual(APIClient.providerError(status: 402, body: Data(), host: "h"), .noCredit("h"), "402 Payment Required")
        if case .http(let status, _) = APIClient.providerError(status: 500, body: Data("oops".utf8), host: "h") {
            expectEqual(status, 500, "non-JSON body falls back to status")
        } else {
            expect(false, "500 maps to http")
        }
        expect(ProviderError.noCredit("api.example.test").localizedDescription.contains("out of credit"), "message")
    }
}

enum VocabularyTests {
    static func run() {
        expectEqual(AppSettings.parseVocabulary("Kubernetes, Zara\n  zara ,\n\nPostgreSQL"),
                    ["Kubernetes", "Zara", "PostgreSQL"], "split, trim, de-duplicate ignoring case")

        expectEqual(VocabularyPrompt.whisperPrompt(for: []), nil)
        expectEqual(VocabularyPrompt.whisperPrompt(for: ["Zara", "Kubernetes"]), "Zara, Kubernetes.")
        let many = (0..<500).map { "word\($0)" }
        let prompt = VocabularyPrompt.whisperPrompt(for: many) ?? ""
        expect(prompt.count <= VocabularyPrompt.maxWhisperPromptCharacters + 1, "whisper prompt capped")

        expectEqual(VocabularyPrompt.cleanupInstructions(for: []), "")
        let lines = VocabularyPrompt.cleanupInstructions(for: ["Zara"])
        expect(lines.contains("- Zara"), "word listed")
        expect(lines.contains("Never insert"), "guards against inventing words")

        let form = TranscriptionService.makeForm(
            audio: Data(), fileName: "a.wav", model: "m", language: "", vocabulary: ["Zara"]
        )
        expect(String(decoding: form.body, as: UTF8.self).contains("name=\"prompt\"\r\n\r\nZara.\r\n"), "prompt field")

        let body = CleanupService.requestBody(model: "m", rawTranscript: "hi", vocabulary: ["Zara"])
        let system = (body["messages"] as? [[String: String]])?.first?["content"] ?? ""
        expect(system.contains("- Zara"), "vocabulary in cleanup system prompt")
    }
}

enum InsertionCoreTests {
    static func run() {
        expect(InsertionCore.isSupportedTextControl(role: "AXTextArea", subrole: nil), "text area")
        expect(InsertionCore.isSupportedTextControl(role: "AXTextField", subrole: "AXSearchField"), "search field")
        expect(!InsertionCore.isSupportedTextControl(role: "AXTextField", subrole: "AXSecureTextField"), "never passwords")
        expect(!InsertionCore.isSupportedTextControl(role: "AXButton", subrole: nil), "not buttons")

        // Synthetic accessibility tree: index → (role, parent)
        let tree: [Int: (String, Int?)] = [0: ("AXTextArea", 1), 1: ("AXGroup", 2), 2: ("AXWebArea", 3), 3: ("AXWindow", nil)]
        expect(InsertionCore.isWebContent(of: 0, parent: { tree[$0]?.1 }, role: { tree[$0]?.0 }), "inside web area")
        let native: [Int: (String, Int?)] = [0: ("AXTextArea", 1), 1: ("AXScrollArea", 2), 2: ("AXWindow", nil)]
        expect(!InsertionCore.isWebContent(of: 0, parent: { native[$0]?.1 }, role: { native[$0]?.0 }), "native field")

        expectEqual(InsertionCore.expectedValue(original: "Hello world", selection: NSRange(location: 6, length: 5),
                                                inserting: "there"), "Hello there", "replace selection")
        expectEqual(InsertionCore.expectedValue(original: "Hi", selection: NSRange(location: 2, length: 0),
                                                inserting: " you"), "Hi you", "insert at cursor")
        expectEqual(InsertionCore.expectedValue(original: "Hi", selection: NSRange(location: 5, length: 0),
                                                inserting: "x"), nil, "out of range")
        expectEqual(InsertionCore.expectedValue(original: "a😀b", selection: NSRange(location: 2, length: 0),
                                                inserting: "x"), nil, "never splits an emoji")

        expectEqual(InsertionCore.classify(original: "a", expected: "ab", observed: "ab"), .inserted)
        expectEqual(InsertionCore.classify(original: "a", expected: "ab", observed: "a"), .notInserted)
        expectEqual(InsertionCore.classify(original: "a", expected: "ab", observed: "abb"), .unverified)
        expectEqual(InsertionCore.classify(original: "a", expected: "ab", observed: nil), .unverified)
    }
}

enum AudioLevelTests {
    static func run() {
        expectEqual(AudioRecorder.normalizedLevel(decibels: -160), 0)
        expectEqual(AudioRecorder.normalizedLevel(decibels: -50), 0)
        expectEqual(AudioRecorder.normalizedLevel(decibels: -25), 0.5)
        expectEqual(AudioRecorder.normalizedLevel(decibels: 0), 1)
        expectEqual(AudioRecorder.normalizedLevel(decibels: 3), 1, "clipped")
        expectEqual(AudioRecorder.normalizedLevel(decibels: -.infinity), 0)
    }
}

enum Phase2SettingsTests {
    static func run() {
        let suite = "typeless.tests.phase2.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return expect(false, "defaults suite") }
        defer { defaults.removePersistentDomain(forName: suite) }

        let fresh = AppSettings.load(from: defaults)
        expectEqual(fresh.trigger, .fn)
        expect(fresh.insertDirectly, "direct typing on by default")
        expectEqual(fresh.transcriptionTimeout, AppSettings.defaultTimeout)

        var changed = fresh
        changed.trigger = .rightOption
        changed.vocabulary = ["Zara", " zara ", "Kube"]
        changed.insertDirectly = false
        changed.save(to: defaults)
        let loaded = AppSettings.load(from: defaults)
        expectEqual(loaded.trigger, .rightOption)
        expectEqual(loaded.vocabulary, ["Zara", "Kube"])
        expectEqual(loaded.insertDirectly, false)

        defaults.set(90.0, forKey: AppSettings.Key.transcriptionTimeout)
        defaults.set(-3.0, forKey: AppSettings.Key.cleanupTimeout)
        defaults.set("bogus", forKey: AppSettings.Key.trigger)
        let custom = AppSettings.load(from: defaults)
        expectEqual(custom.transcriptionTimeout, 90, "custom timeout")
        expectEqual(custom.cleanupTimeout, AppSettings.defaultTimeout, "negative timeout ignored")
        expectEqual(custom.trigger, .fn, "unknown trigger falls back to Fn")
    }
}
