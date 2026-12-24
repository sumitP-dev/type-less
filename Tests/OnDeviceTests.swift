import Foundation

enum EngineRoutingTests {
    /// What this Mac (macOS 26.7) reported, trimmed.
    static let mac = OnDeviceCapabilities(
        transcriberLocales: ["de-DE", "en-GB", "en-IN", "en-US", "es-ES", "es-MX", "fr-FR", "ja-JP", "zh-CN", "zh-TW", "yue-CN"],
        dictationLocales: ["ar-SA", "en-IN", "en-US", "hi-IN", "nb-NO", "ru-RU", "zh-CN", "zh-HK"],
        llm: .available,
        llmLanguages: ["en", "fr", "de", "es", "ja", "zh"]
    )

    static func run() {
        func speech(_ code: String, _ choice: EngineChoice = .auto, caps: OnDeviceCapabilities = mac,
                    system: String = "en_IN") -> SpeechPlan {
            EngineRouting.speechPlan(language: SpeechLanguage.resolve(code), choice: choice, capabilities: caps, systemLocale: system)
        }

        // Speech: newer model first, the Mac's own region preferred
        expectEqual(speech("en"), .onDevice(locale: "en-IN", model: .transcriber), "Indian English Mac")
        expectEqual(speech("en", system: "fr_FR"), .onDevice(locale: "en-US", model: .transcriber), "default region")
        expectEqual(speech(""), .onDevice(locale: "en-IN", model: .transcriber), "auto uses the Mac's language")
        expectEqual(speech("", system: "hi_IN@rg=inzzzz"), .onDevice(locale: "hi-IN", model: .dictation), "locale extras dropped")
        expectEqual(speech("hi"), .onDevice(locale: "hi-IN", model: .dictation), "Hindi via the dictation model")
        expectEqual(speech("no"), .onDevice(locale: "nb-NO", model: .dictation), "Norwegian is nb")
        expectEqual(speech("zh"), .onDevice(locale: "zh-CN", model: .transcriber), "Simplified Chinese")
        expectEqual(speech("zh-Hant"), .onDevice(locale: "zh-TW", model: .transcriber), "Traditional Chinese")
        expectEqual(speech("ta"), .provider, "Tamil isn't on this Mac: provider")
        expectEqual(speech("hi-Latn"), .provider, "Hinglish always uses Whisper")
        expectEqual(speech("en", .provider), .provider, "provider forced")
        expectEqual(speech("en", caps: .none), .provider, "older macOS")
        if case .unavailable(let message) = speech("ta", .onDevice) {
            expect(message.contains("Tamil"), "explains which language")
        } else {
            expect(false, "only-this-Mac with an unsupported language is unavailable")
        }

        // Cleanup
        func cleanup(_ code: String, _ choice: EngineChoice = .auto, caps: OnDeviceCapabilities = mac,
                     hasProvider: Bool = true) -> CleanupPlan {
            EngineRouting.cleanupPlan(language: SpeechLanguage.resolve(code), choice: choice, capabilities: caps,
                                      systemLocale: "en_IN", hasProvider: hasProvider)
        }
        expectEqual(cleanup("en"), .onDevice)
        expectEqual(cleanup(""), .onDevice, "auto → Mac language English")
        expectEqual(cleanup("hi"), .provider, "Apple Intelligence doesn't write Hindi")
        expectEqual(cleanup("hi", hasProvider: false), .none, "no key: typed as heard")
        expectEqual(cleanup("hi-Latn"), .provider, "Hinglish needs the provider")
        expectEqual(cleanup("hi", .onDevice), .none, "only this Mac never uses the provider")
        expectEqual(cleanup("en", .provider), .provider)
        expectEqual(cleanup("en", .provider, hasProvider: false), .none)
        var off = mac
        off.llm = .appleIntelligenceOff
        expectEqual(cleanup("en", caps: off), .provider, "Apple Intelligence off: provider")
        expectEqual(cleanup("en", caps: off, hasProvider: false), .none)

        // Helpers
        expectEqual(EngineRouting.normalized("en_IN@rg=inzzzz"), "en-IN")
        expectEqual(EngineRouting.languageCode(of: "yue-CN"), "yue")
        expect(OnDeviceLLMStatus.appleIntelligenceOff.explanation.contains("Apple Intelligence"), "explains how to enable")

        // Settings
        let suite = "typeless.tests.phase5.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return expect(false, "defaults suite") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let fresh = AppSettings.load(from: defaults)
        expectEqual(fresh.speechEngine, .auto)
        expectEqual(fresh.cleanupEngine, .auto)
        var changed = fresh
        changed.speechEngine = .onDevice
        changed.cleanupEngine = .provider
        changed.save(to: defaults)
        let loaded = AppSettings.load(from: defaults)
        expectEqual(loaded.speechEngine, .onDevice)
        expectEqual(loaded.cleanupEngine, .provider)
        defaults.set("bogus", forKey: AppSettings.Key.speechEngine)
        expectEqual(AppSettings.load(from: defaults).speechEngine, .auto, "junk falls back to auto")

        // Shared prompts: provider and on-device get the same instructions
        let prompt = CleanupService.prompts(rawTranscript: "um hello", language: SpeechLanguage.resolve("fr"))
        let body = CleanupService.requestBody(model: "m", rawTranscript: "um hello", language: SpeechLanguage.resolve("fr"))
        let messages = body["messages"] as? [[String: Any]]
        expectEqual(messages?.first?["content"] as? String, prompt.system, "same system prompt")
        expectEqual(messages?.last?["content"] as? String, prompt.user, "same user message")
    }
}
