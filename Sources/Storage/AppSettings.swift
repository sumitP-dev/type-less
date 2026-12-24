import Foundation

extension Notification.Name {
    /// Posted after AppSettings.save(), so running parts (like the shortcut monitor) can update.
    static let typelessSettingsDidChange = Notification.Name("app.typeless.settingsDidChange")
}

/// Non-secret settings, kept in UserDefaults. The API key lives in KeychainStore.
struct AppSettings: Equatable {
    static let defaultBaseURL = "https://api.groq.com/openai/v1"
    static let defaultTranscriptionModel = "whisper-large-v3-turbo"
    static let defaultCleanupModel = "openai/gpt-oss-20b"
    static let defaultTimeout: TimeInterval = 20

    var provider: ProviderPreset = .groq
    var baseURL: String = AppSettings.defaultBaseURL
    /// Speech-to-text server when it differs from baseURL (e.g. a local Whisper server). Empty = same as baseURL.
    var transcriptionBaseURL: String = ""
    var transcriptionModel: String = AppSettings.defaultTranscriptionModel
    var cleanupModel: String = AppSettings.defaultCleanupModel
    /// When false, the raw transcript is inserted word for word.
    var cleanupEnabled: Bool = true
    /// The speaking language's code (see SpeechLanguage), e.g. "hi" or "hi-Latn" for Hinglish. Empty = auto-detect.
    var language: String = ""
    /// The key held to dictate.
    var trigger: ShortcutTrigger = .fn
    /// Names, jargon and project words to spell exactly as given.
    var vocabulary: [String] = []
    /// Type straight into native text fields through Accessibility, leaving the clipboard alone.
    var insertDirectly: Bool = true
    /// Send nearby text from the current app with the cleanup request, so names on screen are spelled right.
    var useContext: Bool = true
    /// When text is selected as you start, treat what you say as an instruction to rewrite it.
    var editModeEnabled: Bool = true
    /// Keep a private list of past dictations on this Mac.
    var keepHistory: Bool = true
    /// Once a day, ask GitHub whether a newer version exists (no personal data is sent).
    var checkForUpdates: Bool = true
    /// Where speech becomes text: on this Mac when possible (auto), only on this Mac, or the provider.
    var speechEngine: EngineChoice = .auto
    /// Where cleanup and Edit Mode run.
    var cleanupEngine: EngineChoice = .auto
    /// The welcome guide has been finished (or skipped).
    var hasCompletedOnboarding: Bool = false
    /// Network timeouts. Not shown in the UI; change with `defaults write app.typeless …`.
    var transcriptionTimeout: TimeInterval = AppSettings.defaultTimeout
    var cleanupTimeout: TimeInterval = AppSettings.defaultTimeout

    enum Key {
        static let provider = "provider"
        static let baseURL = "baseURL"
        static let transcriptionBaseURL = "transcriptionBaseURL"
        static let useContext = "useContext"
        static let editModeEnabled = "editModeEnabled"
        static let keepHistory = "keepHistory"
        static let checkForUpdates = "checkForUpdates"
        static let speechEngine = "speechEngine"
        static let cleanupEngine = "cleanupEngine"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let transcriptionModel = "transcriptionModel"
        static let cleanupModel = "cleanupModel"
        static let cleanupEnabled = "cleanupEnabled"
        static let language = "language"
        static let trigger = "trigger"
        static let vocabulary = "vocabulary"
        static let insertDirectly = "insertDirectly"
        static let transcriptionTimeout = "transcription_timeout_seconds"
        static let cleanupTimeout = "cleanup_timeout_seconds"
    }

    static func load(from defaults: UserDefaults = .standard) -> AppSettings {
        var settings = AppSettings()
        if let value = nonEmpty(defaults.string(forKey: Key.baseURL)) { settings.baseURL = value }
        if let value = nonEmpty(defaults.string(forKey: Key.transcriptionModel)) { settings.transcriptionModel = value }
        if let value = nonEmpty(defaults.string(forKey: Key.cleanupModel)) { settings.cleanupModel = value }
        if defaults.object(forKey: Key.cleanupEnabled) != nil {
            settings.cleanupEnabled = defaults.bool(forKey: Key.cleanupEnabled)
        }
        settings.language = defaults.string(forKey: Key.language) ?? ""
        settings.transcriptionBaseURL = defaults.string(forKey: Key.transcriptionBaseURL) ?? ""
        if let raw = defaults.string(forKey: Key.provider), let provider = ProviderPreset(rawValue: raw) {
            settings.provider = provider
        } else {
            settings.provider = ProviderPreset.detect(baseURL: settings.baseURL)
        }
        settings.useContext = bool(defaults, Key.useContext, default: true)
        settings.editModeEnabled = bool(defaults, Key.editModeEnabled, default: true)
        settings.keepHistory = bool(defaults, Key.keepHistory, default: true)
        settings.checkForUpdates = bool(defaults, Key.checkForUpdates, default: true)
        settings.speechEngine = defaults.string(forKey: Key.speechEngine).flatMap(EngineChoice.init(rawValue:)) ?? .auto
        settings.cleanupEngine = defaults.string(forKey: Key.cleanupEngine).flatMap(EngineChoice.init(rawValue:)) ?? .auto
        settings.hasCompletedOnboarding = bool(defaults, Key.hasCompletedOnboarding, default: false)
        if let raw = defaults.string(forKey: Key.trigger), let trigger = ShortcutTrigger(rawValue: raw) {
            settings.trigger = trigger
        }
        settings.vocabulary = normalizedVocabulary(defaults.stringArray(forKey: Key.vocabulary) ?? [])
        if defaults.object(forKey: Key.insertDirectly) != nil {
            settings.insertDirectly = defaults.bool(forKey: Key.insertDirectly)
        }
        settings.transcriptionTimeout = positive(defaults.double(forKey: Key.transcriptionTimeout)) ?? defaultTimeout
        settings.cleanupTimeout = positive(defaults.double(forKey: Key.cleanupTimeout)) ?? defaultTimeout
        return settings
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(baseURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.baseURL)
        defaults.set(transcriptionModel.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.transcriptionModel)
        defaults.set(cleanupModel.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.cleanupModel)
        defaults.set(cleanupEnabled, forKey: Key.cleanupEnabled)
        defaults.set(language.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.language)
        defaults.set(trigger.rawValue, forKey: Key.trigger)
        defaults.set(AppSettings.normalizedVocabulary(vocabulary), forKey: Key.vocabulary)
        defaults.set(insertDirectly, forKey: Key.insertDirectly)
        defaults.set(provider.rawValue, forKey: Key.provider)
        defaults.set(transcriptionBaseURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.transcriptionBaseURL)
        defaults.set(useContext, forKey: Key.useContext)
        defaults.set(editModeEnabled, forKey: Key.editModeEnabled)
        defaults.set(keepHistory, forKey: Key.keepHistory)
        defaults.set(checkForUpdates, forKey: Key.checkForUpdates)
        defaults.set(speechEngine.rawValue, forKey: Key.speechEngine)
        defaults.set(cleanupEngine.rawValue, forKey: Key.cleanupEngine)
        defaults.set(hasCompletedOnboarding, forKey: Key.hasCompletedOnboarding)
        // Timeouts are only written by `defaults write`; leave them untouched here.
        NotificationCenter.default.post(name: .typelessSettingsDidChange, object: nil)
    }

    /// The server used for speech-to-text.
    var effectiveTranscriptionBaseURL: String {
        let separate = transcriptionBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return separate.isEmpty ? baseURL : separate
    }

    /// Switches to a preset, filling in its server and models. Custom keeps whatever is set now.
    mutating func apply(_ preset: ProviderPreset) {
        provider = preset
        guard preset != .custom else { return }
        baseURL = preset.baseURL
        transcriptionBaseURL = preset.transcriptionBaseURL
        transcriptionModel = preset.transcriptionModel
        cleanupModel = preset.cleanupModel
    }

    /// Splits free text (commas or new lines) into a clean, de-duplicated word list.
    static func parseVocabulary(_ text: String) -> [String] {
        normalizedVocabulary(text.components(separatedBy: CharacterSet(charactersIn: ",\n")))
    }

    static func normalizedVocabulary(_ words: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for word in words {
            let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed.lowercased()).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    private static func bool(_ defaults: UserDefaults, _ key: String, default value: Bool) -> Bool {
        defaults.object(forKey: key) == nil ? value : defaults.bool(forKey: key)
    }

    private static func positive(_ value: Double) -> Double? {
        value > 0 ? value : nil
    }
}
