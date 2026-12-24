import AppKit
import Combine
import SwiftUI

struct SettingsView: View {
    let openHistory: () -> Void
    let openWelcome: () -> Void

    @State private var settings = AppSettings.load()
    /// Keys typed per provider this session, so switching presets back and forth keeps what you entered.
    @State private var keys: [ProviderPreset: String] = [:]
    @State private var micStatus = PermissionsService.microphone
    @State private var axStatus = PermissionsService.accessibility
    @State private var savedNote: String?
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var loginError: String?
    @State private var vocabularyText: String = AppSettings.load().vocabulary.joined(separator: "\n")

    private let refresh = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                howToCard
                SettingsUI.section("Permissions") { permissions }
                SettingsUI.section("Shortcut") { shortcut }
                SettingsUI.section("Speaking language") { LanguagePicker(code: $settings.language) }
                SettingsUI.section("Engine") { EngineSection(settings: $settings, providerKey: key(for: settings.provider)) }
                SettingsUI.section("Provider") { provider }
                SettingsUI.section("Cleanup") { cleanup }
                SettingsUI.section("Context & Edit Mode") { smarts }
                SettingsUI.section("Vocabulary") { vocabulary }
                SettingsUI.section("Typing") { typing }
                SettingsUI.section("History") { history }
                SettingsUI.section("General") { general }
                footer
            }
            .padding(.horizontal, 32)
            .padding(.top, 36)
            .padding(.bottom, 28)
        }
        .frame(minWidth: 540, minHeight: 600)
        .background(TLColor.paper)
        .foregroundStyle(TLColor.ink)
        .tint(TLColor.accent)
        .onReceive(NotificationCenter.default.publisher(for: .typelessSettingsDidChange)) { _ in
            // The language can also be changed from the menu bar; keep this window in step.
            settings.language = AppSettings.load().language
        }
        .onReceive(refresh) { _ in
            micStatus = PermissionsService.microphone
            axStatus = PermissionsService.accessibility
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("type-less")
                .font(.tlRetroTitle(40))
                .foregroundStyle(TLColor.ink.opacity(0.92))
            Text("Stop typing. Start talking.")
                .font(.tlSerif(19, italic: true))
                .foregroundStyle(TLColor.muted)
        }
    }

    private var howToCard: some View {
        let key = settings.trigger.shortName
        return VStack(alignment: .leading, spacing: 8) {
            Text("Hold  \(key)  → talk, let go, it's typed").font(.tlRetro(14, .bold))
            Text("\u{2318} + \(key)  → hands-free, tap \(key) to stop").font(.tlRetro(14, .bold))
            Text("Select text + hold \(key)  → say how to change it").font(.tlRetro(14, .bold))
            Text("Esc  → cancel").font(.tlRetro(14, .bold))
            Text("Tip: in System Settings › Keyboard, set \u{201C}Press \u{1F310} key to\u{201D} to \u{201C}Do Nothing\u{201D} so the emoji picker doesn't pop up.")
                .font(.tlSans(12))
                .foregroundStyle(TLColor.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(TLColor.card))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(TLColor.line))
    }

    private var permissions: some View {
        VStack(spacing: 10) {
            SettingsUI.permissionRow(
                title: "Microphone",
                detail: "To hear you while you dictate.",
                status: micStatus,
                action: {
                    if micStatus == .notDetermined {
                        PermissionsService.requestMicrophone { _ in micStatus = PermissionsService.microphone }
                    } else {
                        PermissionsService.openMicrophoneSettings()
                    }
                }
            )
            SettingsUI.permissionRow(
                title: "Accessibility",
                detail: "To notice your shortcut, read nearby text and type for you.",
                status: axStatus,
                action: {
                    PermissionsService.requestAccessibility()
                    PermissionsService.openAccessibilitySettings()
                }
            )
        }
    }

    private var shortcut: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach(ShortcutTrigger.allCases) { trigger in
                    SettingsUI.chip(trigger.displayName, selected: settings.trigger == trigger) {
                        settings.trigger = trigger
                    }
                }
            }
            Text("Hold it to talk. Add \u{2318} for hands-free; pressing \u{2318} while holding also switches to hands-free. Takes effect when you click Save.")
                .font(.tlSans(11))
                .foregroundStyle(TLColor.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var provider: some View {
        let preset = settings.provider
        let showsTranscriptionURL = preset == .local || preset == .custom || !settings.transcriptionBaseURL.isEmpty
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(ProviderPreset.allCases) { option in
                    SettingsUI.chip(option.displayName, selected: preset == option) { select(option) }
                }
            }
            SettingsUI.field("API key", hint: preset.keyHint) {
                SecureField(preset.keyPlaceholder, text: keyBinding)
            }
            .disabled(preset == .local)
            .opacity(preset == .local ? 0.5 : 1)
            KeyTestButton(baseURL: settings.baseURL, apiKey: key(for: preset), requiresKey: preset.needsKey)

            SettingsUI.field(showsTranscriptionURL ? "Cleanup server (API base URL)" : "API base URL",
                             hint: "Any OpenAI-compatible server: Groq, OpenAI, Ollama, LM Studio.") {
                TextField("https://…/v1", text: $settings.baseURL)
            }
            if showsTranscriptionURL {
                SettingsUI.field("Transcription server", hint: "Where audio goes. Blank = same as above.") {
                    TextField(settings.baseURL.isEmpty ? "https://…/v1" : settings.baseURL, text: $settings.transcriptionBaseURL)
                }
            }
            SettingsUI.field("Transcription model", hint: "Whisper model at your provider.") {
                TextField(preset.transcriptionModel, text: $settings.transcriptionModel)
            }
        }
    }

    private var cleanup: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsUI.toggle(
                "Clean up my words",
                detail: "Removes \u{201C}um\u{201D}s and fixes punctuation. Turn off for word-for-word text.",
                isOn: $settings.cleanupEnabled
            )
            SettingsUI.field("Cleanup & editing model") {
                TextField(settings.provider.cleanupModel, text: $settings.cleanupModel)
            }
        }
    }

    private var smarts: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsUI.toggle(
                "Use nearby text for better spelling",
                detail: "Sends a little of the text around your cursor with the cleanup request, so names and terms on screen come out right. Never read in password fields or password managers; things that look like keys or tokens are blanked out.",
                isOn: $settings.useContext
            )
            SettingsUI.toggle(
                "Edit Mode",
                detail: "Select text, hold \(settings.trigger.shortName) and say what to change (\u{201C}make this friendlier\u{201D}, \u{201C}turn into bullets\u{201D}). The selection is rewritten in place.",
                isOn: $settings.editModeEnabled
            )
        }
    }

    private var vocabulary: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Words to always spell exactly").font(.tlSans(12, .semibold)).foregroundStyle(TLColor.muted)
            TextEditor(text: $vocabularyText)
                .font(.tlSans(14))
                .scrollContentBackground(.hidden)
                .frame(height: 88)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.55)))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(TLColor.line))
            Text("Names, jargon, project words. One per line or separated by commas.")
                .font(.tlSans(11))
                .foregroundStyle(TLColor.faint)
        }
    }

    private var typing: some View {
        SettingsUI.toggle(
            "Type directly into text fields",
            detail: "Leaves your clipboard alone in native apps. Browsers and Electron apps always use paste.",
            isOn: $settings.insertDirectly
        )
    }

    private var history: some View {
        HStack(alignment: .center, spacing: 12) {
            SettingsUI.toggle(
                "Keep a history on this Mac",
                detail: "Past dictations, searchable. Stored only on this Mac, never uploaded.",
                isOn: $settings.keepHistory
            )
            SettingsUI.outlineButton("Open History", action: openHistory)
        }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsUI.toggle(
                "Open at login",
                detail: "Start type-less when you log in. Takes effect right away.",
                isOn: Binding(
                    get: { launchAtLogin },
                    set: { enabled in
                        loginError = LaunchAtLogin.set(enabled)
                        launchAtLogin = LaunchAtLogin.isEnabled
                    }
                )
            )
            if let loginError {
                Text(loginError).font(.tlSans(12)).foregroundStyle(TLColor.plum)
            }
            SettingsUI.toggle(
                "Check for updates",
                detail: "Once a day, ask GitHub if a newer version exists. Nothing about you is sent.",
                isOn: $settings.checkForUpdates
            )
            HStack(spacing: 12) {
                Text("Version \(appVersion)").font(.tlSans(12)).foregroundStyle(TLColor.muted)
                SettingsUI.outlineButton("Welcome Guide", action: openWelcome)
            }
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    private var footer: some View {
        HStack {
            if let savedNote {
                Text(savedNote).font(.tlSans(13)).foregroundStyle(TLColor.muted)
            }
            Spacer()
            Button(action: save) {
                Text("Save")
                    .font(.tlSans(14, .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(TLColor.accent))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: - Keys & presets

    private var keyBinding: Binding<String> {
        Binding(
            get: { key(for: settings.provider) },
            set: { keys[settings.provider] = $0 }
        )
    }

    private func key(for preset: ProviderPreset) -> String {
        if let typed = keys[preset] { return typed }
        return KeychainStore.read(account: preset.keyAccount) ?? ""
    }

    private func select(_ preset: ProviderPreset) {
        guard preset != settings.provider else { return }
        settings.apply(preset)
    }

    private func save() {
        settings.vocabulary = AppSettings.parseVocabulary(vocabularyText)
        vocabularyText = settings.vocabulary.joined(separator: "\n")
        settings.save()

        var keySaved = true
        for (preset, value) in keys {
            keySaved = KeychainStore.save(value, account: preset.keyAccount) && keySaved
        }
        keys = [:]

        let missingKey = !AppDelegate.canDictate(settings)
        savedNote = !keySaved ? "Couldn't save the key to the Keychain."
            : missingKey ? "Saved. Add a \(settings.provider.displayName) key to start."
            : "Saved."
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { savedNote = nil }
    }
}
