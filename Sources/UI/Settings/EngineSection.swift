import AppKit
import SwiftUI

/// Settings › Engine: where speech-to-text and cleanup run, and what that means for the chosen language.
struct EngineSection: View {
    @Binding var settings: AppSettings
    /// The key typed in Settings but maybe not saved yet, so the status reflects it.
    let providerKey: String
    @ObservedObject private var support = OnDeviceSupport.shared
    @State private var downloadError: String?

    private var language: SpeechLanguage { SpeechLanguage.resolve(settings.language) }
    private var systemLocale: String { Locale.current.identifier }
    private var hasProvider: Bool {
        !settings.provider.needsKey || !providerKey.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Speech-to-text").font(.tlSans(13, .semibold)).foregroundStyle(TLColor.muted)
                choices($settings.speechEngine)
                speechStatus
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Cleanup & Edit Mode").font(.tlSans(13, .semibold)).foregroundStyle(TLColor.muted)
                choices($settings.cleanupEngine)
                cleanupStatus
            }
        }
        .task { await support.refresh() }
    }

    private func choices(_ choice: Binding<EngineChoice>) -> some View {
        HStack(spacing: 8) {
            SettingsUI.chip("Auto", selected: choice.wrappedValue == .auto) { choice.wrappedValue = .auto }
            SettingsUI.chip("Only this Mac", selected: choice.wrappedValue == .onDevice) { choice.wrappedValue = .onDevice }
            SettingsUI.chip(settings.provider.displayName, selected: choice.wrappedValue == .provider) {
                choice.wrappedValue = .provider
            }
        }
    }

    // MARK: - Speech status

    @ViewBuilder
    private var speechStatus: some View {
        let plan = EngineRouting.speechPlan(
            language: language, choice: settings.speechEngine, capabilities: support.capabilities, systemLocale: systemLocale)
        let name = language.isAuto ? "Your Mac's language" : language.englishName
        switch plan {
        case .onDevice(let locale, let model):
            if let progress = support.downloads[OnDeviceSupport.key(locale, model)] {
                status("arrow.down.circle", "Downloading the \(name) speech model… \(Int(progress * 100))%", good: true)
            } else if support.isInstalled(locale, model) {
                status("checkmark.seal.fill", "\(name) is transcribed on this Mac, with live preview. Your voice never leaves it.", good: true)
            } else {
                HStack(spacing: 10) {
                    status("arrow.down.circle", "\(name) runs on this Mac after a one-time download (managed by macOS).", good: true)
                    SettingsUI.outlineButton("Download") { download(locale, model) }
                }
            }
            if let downloadError { status("exclamationmark.triangle.fill", downloadError, good: false) }
        case .provider:
            if settings.speechEngine == .provider {
                status("cloud", "Audio is sent to \(settings.provider.displayName) to be transcribed.", good: hasProvider)
            } else if !support.capabilities.hasOnDeviceSpeech {
                status("cloud", "On-device speech needs macOS 26. Audio goes to \(settings.provider.displayName).", good: hasProvider)
            } else {
                status("cloud", "\(name) isn't available on this Mac, so \(settings.provider.displayName) is used.", good: hasProvider)
            }
            if !hasProvider {
                status("key", "Add a \(settings.provider.displayName) key below, or pick a language this Mac supports.", good: false)
            }
        case .unavailable(let message):
            status("exclamationmark.triangle.fill", message, good: false)
        }
    }

    // MARK: - Cleanup status

    @ViewBuilder
    private var cleanupStatus: some View {
        let plan = EngineRouting.cleanupPlan(
            language: language, choice: settings.cleanupEngine, capabilities: support.capabilities,
            systemLocale: systemLocale, hasProvider: hasProvider)
        switch plan {
        case .onDevice:
            status("checkmark.seal.fill", "Apple Intelligence cleans up your words on this Mac.", good: true)
        case .provider:
            status("cloud", "\(settings.provider.displayName) cleans up your words. \(cleanupReason)", good: true)
        case .none:
            status("info.circle", "Your words are typed as heard (with punctuation). \(cleanupReason)", good: false)
        }
        if support.capabilities.llm == .appleIntelligenceOff && settings.cleanupEngine != .provider {
            SettingsUI.outlineButton("Open Apple Intelligence Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    private var cleanupReason: String {
        let caps = support.capabilities
        if settings.cleanupEngine == .provider { return "" }
        if caps.llm != .available { return caps.llm.explanation }
        if let code = EngineRouting.writingLanguageCode(language, systemLocale: systemLocale), !caps.llmLanguages.contains(code) {
            return "Apple Intelligence doesn't write \(language.isAuto ? "this language" : language.englishName) yet."
        }
        if language.isMixed { return "Apple Intelligence doesn't write Hinglish yet." }
        return ""
    }

    // MARK: - Helpers

    private func status(_ symbol: String, _ text: String, good: Bool) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
        }
        .font(.tlSans(12))
        .foregroundStyle(good ? TLColor.accent : TLColor.plum)
    }

    private func download(_ locale: String, _ model: OnDeviceSpeechModel) {
        downloadError = nil
        Task {
            do {
                try await support.download(locale, model)
            } catch {
                downloadError = "Download failed: \(error.localizedDescription)"
            }
        }
    }
}
