import Foundation

/// Where speech-to-text or cleanup runs.
enum EngineChoice: String, CaseIterable, Identifiable {
    /// On this Mac when it can, otherwise the provider (Groq by default).
    case auto
    /// Only on this Mac. Nothing is ever sent to a provider.
    case onDevice
    /// Always the provider.
    case provider

    var id: String { rawValue }
}

/// Which of Apple's two speech models to use. `transcriber` (SpeechTranscriber) is the newer, more
/// accurate one; `dictation` (DictationTranscriber) covers more languages, including Hindi.
enum OnDeviceSpeechModel: String, Equatable {
    case transcriber
    case dictation
}

/// Status of Apple's on-device language model (Apple Intelligence), used for cleanup and Edit Mode.
enum OnDeviceLLMStatus: Equatable {
    case available
    case appleIntelligenceOff
    case notReady
    case unsupportedMac
    case unsupportedOS

    var explanation: String {
        switch self {
        case .available: return "Apple Intelligence is on. Cleanup runs on this Mac."
        case .appleIntelligenceOff: return "Turn on Apple Intelligence in System Settings to clean up on this Mac."
        case .notReady: return "Apple Intelligence is still downloading. Try again later."
        case .unsupportedMac: return "This Mac doesn't support Apple Intelligence."
        case .unsupportedOS: return "On-device cleanup needs macOS 26 or later."
        }
    }
}

/// What this Mac can do on its own. Filled in at launch by OnDeviceSupport; pure data here.
struct OnDeviceCapabilities: Equatable {
    /// BCP-47 identifiers ("en-IN") each speech model supports.
    var transcriberLocales: [String] = []
    var dictationLocales: [String] = []
    var llm: OnDeviceLLMStatus = .unsupportedOS
    /// Language codes ("en", "fr") the on-device language model writes well.
    var llmLanguages: Set<String> = []

    static let none = OnDeviceCapabilities()

    var hasOnDeviceSpeech: Bool { !transcriberLocales.isEmpty || !dictationLocales.isEmpty }
}

enum SpeechPlan: Equatable {
    case onDevice(locale: String, model: OnDeviceSpeechModel)
    case provider
    /// "Only this Mac" was chosen but this language can't be transcribed on this Mac.
    case unavailable(String)

    var isOnDevice: Bool {
        if case .onDevice = self { return true }
        return false
    }
}

enum CleanupPlan: Equatable {
    case onDevice
    case provider
    /// No cleanup possible: the raw transcript is typed.
    case none
}

/// Pure routing rules: which engine handles this dictation. Unit-tested.
enum EngineRouting {
    static func speechPlan(
        language: SpeechLanguage, choice: EngineChoice, capabilities: OnDeviceCapabilities, systemLocale: String
    ) -> SpeechPlan {
        if choice == .provider { return .provider }
        if let match = onDeviceLocale(for: language, capabilities: capabilities, systemLocale: systemLocale) {
            return .onDevice(locale: match.locale, model: match.model)
        }
        if choice == .onDevice {
            let name = language.isAuto ? "your Mac's language" : language.englishName
            return .unavailable("\(name) can't be transcribed on this Mac. Choose another language, or set "
                                + "Speech-to-text to Auto in Settings.")
        }
        return .provider
    }

    /// - Parameter hasProvider: the provider is usable (it has a key, or needs none).
    static func cleanupPlan(
        language: SpeechLanguage, choice: EngineChoice, capabilities: OnDeviceCapabilities,
        systemLocale: String, hasProvider: Bool
    ) -> CleanupPlan {
        if choice == .provider { return hasProvider ? .provider : .none }
        if capabilities.llm == .available, let code = writingLanguageCode(language, systemLocale: systemLocale),
           capabilities.llmLanguages.contains(code) {
            return .onDevice
        }
        if choice == .onDevice { return .none }
        return hasProvider ? .provider : .none
    }

    /// The language the result is written in, as a code like "en". nil for Hinglish (Roman-letter
    /// Hindi), which the on-device model doesn't handle.
    static func writingLanguageCode(_ language: SpeechLanguage, systemLocale: String) -> String? {
        if language.isMixed { return nil }
        if language.isAuto { return languageCode(of: systemLocale) }
        return language.whisperCode
    }

    /// Picks the best on-device locale for a language: the newer speech model first, then the dictation
    /// model; within a model, your Mac's region (en-IN for an Indian-English Mac), then a common default.
    static func onDeviceLocale(
        for language: SpeechLanguage, capabilities: OnDeviceCapabilities, systemLocale: String
    ) -> (locale: String, model: OnDeviceSpeechModel)? {
        guard !language.isMixed else { return nil } // Hinglish needs Whisper plus Roman-letter cleanup
        let system = normalized(systemLocale)
        let target: String
        if language.isAuto {
            target = languageCode(of: system)
        } else {
            guard let code = language.whisperCode else { return nil }
            target = code == "no" ? "nb" : code // Apple uses Norwegian Bokmål
        }
        let traditionalChinese = language.code == "zh-Hant"

        for (model, locales) in [(OnDeviceSpeechModel.transcriber, capabilities.transcriberLocales),
                                 (.dictation, capabilities.dictationLocales)] {
            let candidates = locales.map(normalized).filter { candidate in
                guard languageCode(of: candidate) == target else { return false }
                if target == "zh" {
                    let traditional = candidate.hasSuffix("-TW") || candidate.hasSuffix("-HK")
                    return traditional == traditionalChinese
                }
                return true
            }
            if let best = preferredLocale(among: candidates, systemLocale: system) { return (best, model) }
        }
        return nil
    }

    private static let defaultRegions: [String: String] = [
        "en": "en-US", "es": "es-ES", "fr": "fr-FR", "de": "de-DE", "pt": "pt-BR", "it": "it-IT",
        "zh": "zh-CN", "nl": "nl-NL"
    ]

    private static func preferredLocale(among candidates: [String], systemLocale: String) -> String? {
        guard !candidates.isEmpty else { return nil }
        if candidates.contains(systemLocale) { return systemLocale }
        let language = languageCode(of: candidates[0])
        if let fallback = defaultRegions[language], candidates.contains(fallback) { return fallback }
        return candidates.sorted().first
    }

    /// "en_IN" → "en-IN"; drops extras like "@rg=inzzzz".
    static func normalized(_ identifier: String) -> String {
        let base = identifier.split(separator: "@").first.map(String.init) ?? identifier
        return base.replacingOccurrences(of: "_", with: "-")
    }

    /// "en-IN" → "en", "yue-CN" → "yue".
    static func languageCode(of identifier: String) -> String {
        normalized(identifier).split(separator: "-").first.map { $0.lowercased() } ?? ""
    }
}
