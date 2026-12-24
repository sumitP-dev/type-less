import Foundation

/// One-click provider setups. Each keeps its own API key in the Keychain, so switching never loses a key.
enum ProviderPreset: String, CaseIterable, Identifiable {
    case groq
    case openai
    case local
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .groq: return "Groq (free)"
        case .openai: return "OpenAI"
        case .local: return "Local (this Mac)"
        case .custom: return "Custom"
        }
    }

    /// Chat / cleanup server.
    var baseURL: String {
        switch self {
        case .groq: return "https://api.groq.com/openai/v1"
        case .openai: return "https://api.openai.com/v1"
        case .local: return "http://localhost:11434/v1" // Ollama
        case .custom: return ""
        }
    }

    /// Speech-to-text server when it differs from `baseURL`. Empty means "same as baseURL".
    var transcriptionBaseURL: String {
        switch self {
        case .local: return "http://localhost:8080/v1" // whisper.cpp server
        default: return ""
        }
    }

    var transcriptionModel: String {
        switch self {
        case .groq: return "whisper-large-v3-turbo"
        case .openai, .local: return "whisper-1"
        case .custom: return ""
        }
    }

    var cleanupModel: String {
        switch self {
        case .groq: return "openai/gpt-oss-20b"
        case .openai: return "gpt-4o-mini"
        case .local: return "llama3.2"
        case .custom: return ""
        }
    }

    /// Hosted providers need a key; local and custom servers often don't.
    var needsKey: Bool {
        self == .groq || self == .openai
    }

    var keyPlaceholder: String {
        switch self {
        case .groq: return "gsk_…"
        case .openai: return "sk-…"
        case .local: return "Not needed"
        case .custom: return "Optional"
        }
    }

    var keyHint: String {
        switch self {
        case .groq: return "Free key from console.groq.com/keys. Optional when everything runs on this Mac. Stored in your Keychain."
        case .openai: return "Key from platform.openai.com/api-keys (needs credit). Stored in your Keychain."
        case .local: return "Runs on your Mac with Ollama + a Whisper server. Nothing leaves your computer. See the README."
        case .custom: return "Any OpenAI-compatible server. Leave blank if it needs no key."
        }
    }

    /// Keychain account holding this preset's key.
    var keyAccount: String { rawValue }

    /// Where to create a key, for the "Get a key" button. Only well-known https pages.
    var keyPageURL: URL? {
        switch self {
        case .groq: return URL(string: "https://console.groq.com/keys")
        case .openai: return URL(string: "https://platform.openai.com/api-keys")
        case .local, .custom: return nil
        }
    }

    /// Best guess for settings saved before presets existed.
    static func detect(baseURL: String) -> ProviderPreset {
        let host = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased() ?? ""
        if host.hasSuffix("groq.com") { return .groq }
        if host.hasSuffix("openai.com") { return .openai }
        if APIClient.isLocalHost(host) { return .local }
        return baseURL.isEmpty ? .groq : .custom
    }
}
