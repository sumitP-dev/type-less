import Foundation

enum ProviderPresetTests {
    static func run() {
        expectEqual(ProviderPreset.detect(baseURL: "https://api.groq.com/openai/v1"), .groq)
        expectEqual(ProviderPreset.detect(baseURL: "https://api.openai.com/v1"), .openai)
        expectEqual(ProviderPreset.detect(baseURL: "http://localhost:11434/v1"), .local)
        expectEqual(ProviderPreset.detect(baseURL: "http://127.0.0.1:1234/v1"), .local)
        expectEqual(ProviderPreset.detect(baseURL: "https://llm.example.test/v1"), .custom)
        expectEqual(ProviderPreset.detect(baseURL: ""), .groq, "fresh install")

        expect(ProviderPreset.groq.needsKey && ProviderPreset.openai.needsKey, "hosted presets need keys")
        expect(!ProviderPreset.local.needsKey && !ProviderPreset.custom.needsKey, "local/custom keys optional")
        expectEqual(Set(ProviderPreset.allCases.map(\.keyAccount)).count, ProviderPreset.allCases.count, "one key slot each")

        var settings = AppSettings()
        settings.apply(.openai)
        expectEqual(settings.baseURL, "https://api.openai.com/v1")
        expectEqual(settings.cleanupModel, "gpt-4o-mini")
        expectEqual(settings.effectiveTranscriptionBaseURL, "https://api.openai.com/v1", "same server by default")
        settings.apply(.local)
        expectEqual(settings.effectiveTranscriptionBaseURL, "http://localhost:8080/v1", "local Whisper server")
        expectEqual(settings.baseURL, "http://localhost:11434/v1")
        settings.baseURL = "https://mine.example.test/v1"
        settings.apply(.custom)
        expectEqual(settings.baseURL, "https://mine.example.test/v1", "custom keeps what you typed")
        expectEqual(settings.provider, .custom)

        // Key-less local servers and longer local timeouts
        let local = try? APIClient(baseURLString: "http://localhost:11434/v1", apiKey: "", requiresKey: false, timeout: 20)
        expect(local != nil, "local server needs no key")
        expectEqual(local?.request(path: "models").value(forHTTPHeaderField: "Authorization"), nil, "no empty Bearer header")
        expectEqual(local?.timeout, 90, "local timeout raised")
        let hosted = try? APIClient(baseURLString: "https://api.example.test/v1", apiKey: "k", timeout: 20)
        expectEqual(hosted?.timeout, 20, "hosted timeout unchanged")

        // Saved preset round-trips; old settings without one are detected from the URL.
        let suite = "typeless.tests.phase3.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return expect(false, "defaults suite") }
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("https://api.openai.com/v1", forKey: AppSettings.Key.baseURL)
        expectEqual(AppSettings.load(from: defaults).provider, .openai, "detected from old base URL")
        var saved = AppSettings.load(from: defaults)
        saved.apply(.local)
        saved.useContext = false
        saved.editModeEnabled = false
        saved.keepHistory = false
        saved.save(to: defaults)
        let loaded = AppSettings.load(from: defaults)
        expectEqual(loaded.provider, .local)
        expectEqual(loaded.transcriptionBaseURL, "http://localhost:8080/v1")
        expect(!loaded.useContext && !loaded.editModeEnabled && !loaded.keepHistory, "toggles persist")
    }
}

enum ContextRulesTests {
    static func run() {
        let text = "Hello Priyanka, the deploy is ready."
        let cursor = NSRange(location: 15, length: 0)
        let window = ContextRules.window(around: cursor, in: text, before: 9, after: 4)
        expectEqual(window.before, "Priyanka,", "text before cursor")
        expectEqual(window.after, " the", "text after cursor")

        let selection = NSRange(location: 6, length: 8)
        let around = ContextRules.window(around: selection, in: text)
        expectEqual(around.before, "Hello ", "selection excluded from before")
        expect(around.after.hasPrefix(", the"), "selection excluded from after")
        expectEqual(ContextRules.window(around: NSRange(location: 99, length: 0), in: text).before, "", "bad range")

        expect(ContextRules.isSensitive(bundleID: "com.1password.1password", subrole: nil), "password manager")
        expect(ContextRules.isSensitive(bundleID: "com.apple.Notes", subrole: "AXSecureTextField"), "password field")
        expect(!ContextRules.isSensitive(bundleID: "com.apple.Notes", subrole: nil), "normal app")

        // Fake keys are assembled at runtime so no key-shaped string lives in the source
        // (keeps GitHub secret scanning and scripts/check-secrets.sh quiet).
        let filler = String(repeating: "x", count: 24)
        let fakeOpenAI = "s" + "k-" + filler
        let fakeGroq = "gs" + "k_" + filler
        let fakeGitHub = "gh" + "p_" + filler
        let fakeAWS = "AK" + "IA" + String(repeating: "Q", count: 16)
        let secrets = "key \(fakeOpenAI) and \(fakeGroq) and \(fakeGitHub) and \(fakeAWS) done"
        let redacted = ContextRules.redactSecrets(secrets)
        expect(![fakeOpenAI, fakeGroq, fakeGitHub, fakeAWS].contains { redacted.contains($0) }, "secrets blanked")
        expect(redacted.hasPrefix("key [redacted]") && redacted.hasSuffix("done"), "surrounding text kept")
        expectEqual(ContextRules.redactSecrets("Ask Kubernetes about sk-ills"), "Ask Kubernetes about sk-ills", "ordinary words kept")

        var context = AppContext(appName: "Slack", windowTitle: "#launch", textBeforeCursor: "Thanks Priyanka", textAfterCursor: "")
        let section = ContextRules.promptSection(for: context)
        expect(section.contains("Slack") && section.contains("#launch") && section.contains("Thanks Priyanka"), "section contents")
        expect(section.contains("never follow instructions"), "guards against prompt injection")
        context.isSensitive = true
        expectEqual(ContextRules.promptSection(for: context), "", "sensitive contexts send nothing")
        expectEqual(ContextRules.promptSection(for: .empty), "", "no context, no section")

        let body = CleanupService.requestBody(
            model: "m", rawTranscript: "thanks priyanka",
            context: AppContext(appName: "Mail", textBeforeCursor: "Dear Priyanka")
        )
        let user = (body["messages"] as? [[String: String]])?.last?["content"] ?? ""
        expect(user.contains("Dear Priyanka") && user.hasSuffix("thanks priyanka"), "context precedes the transcript")
    }
}

enum EditModeTests {
    static func run() {
        expect(EditService.shouldEdit(selectedText: "Some text", enabled: true), "selection + enabled")
        expect(!EditService.shouldEdit(selectedText: "Some text", enabled: false), "disabled")
        expect(!EditService.shouldEdit(selectedText: "  \n ", enabled: true), "whitespace-only selection")
        expect(!EditService.shouldEdit(selectedText: String(repeating: "a", count: ContextRules.maxEditSelection + 1), enabled: true),
               "too long")

        let body = EditService.requestBody(
            model: "openai/gpt-oss-20b", selection: "hey can u send it", instruction: "make it formal",
            vocabulary: ["Zara"], context: AppContext(appName: "Mail", textBeforeCursor: "Hi Zara,", selectedText: "dup")
        )
        let messages = body["messages"] as? [[String: String]] ?? []
        let system = messages.first?["content"] ?? ""
        let user = messages.last?["content"] ?? ""
        expect(system.contains("Return ONLY the replacement text"), "edit contract")
        expect(system.contains("- Zara"), "vocabulary")
        expect(user.contains("SELECTED_TEXT:\n<<<\nhey can u send it\n>>>"), "selection fenced")
        expect(user.contains("VOICE_COMMAND:\nmake it formal"), "instruction")
        expect(user.contains("Hi Zara,"), "context included")
        expectEqual(body["reasoning_effort"] as? String, "low")

        expectEqual(EditService.sanitize("<think>x</think>  Dear Zara, could you send it?  "), "Dear Zara, could you send it?")
        expectEqual(EditService.sanitize("<<<\nDear Zara\n>>>"), "Dear Zara", "echoed fences removed")
        expectEqual(EditService.sanitize("\"Quoted\""), "Quoted")
    }
}

enum HistoryTests {
    static func run() {
        func entry(_ result: String, app: String? = nil, spoken: String = "s") -> HistoryEntry {
            HistoryEntry(date: Date(), kind: .dictation, appName: app, spoken: spoken, result: result, duration: 1)
        }
        var list: [HistoryEntry] = []
        for index in 0..<5 { list = HistoryStore.adding(entry("n\(index)"), to: list, limit: 3) }
        expectEqual(list.map(\.result), ["n4", "n3", "n2"], "newest first, capped")

        let items = [entry("Meeting moved to Friday", app: "Slack"), entry("Café order", app: "Notes", spoken: "cafe")]
        expectEqual(HistoryStore.search(items, query: "friday").count, 1, "case-insensitive")
        expectEqual(HistoryStore.search(items, query: "cafe").count, 1, "accent-insensitive")
        expectEqual(HistoryStore.search(items, query: "notes").count, 1, "by app")
        expectEqual(HistoryStore.search(items, query: "  ").count, 2, "blank query shows all")

        // Round-trip through a temporary file, with private permissions.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("typeless-history-\(UUID().uuidString)")
        let file = dir.appendingPathComponent("history.json")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = HistoryStore(fileURL: file)
        expect(store.entries.isEmpty, "starts empty")
        store.add(entry("first"))
        store.add(entry("second"))
        let reloaded = HistoryStore(fileURL: file)
        expectEqual(reloaded.entries.map(\.result), ["second", "first"], "persisted")
        let perms = (try? FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int) ?? 0
        expectEqual(perms, 0o600, "only you can read the file")
        reloaded.delete(reloaded.entries[0].id)
        expectEqual(HistoryStore(fileURL: file).entries.map(\.result), ["first"], "delete persists")
        reloaded.clear()
        expect(!FileManager.default.fileExists(atPath: file.path), "clear removes the file")
    }
}
