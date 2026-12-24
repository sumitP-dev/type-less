import AppKit
import Combine
import SwiftUI

/// The first-run guide: welcome → permissions → key → practice → done.
/// Reopen it any time from the menu (Welcome Guide…) or Settings › General.
struct WelcomeView: View {
    enum Step: Int, CaseIterable {
        case welcome, permissions, key, practice, done
    }

    let finish: () -> Void

    @State private var step: Step = .welcome
    @State private var settings = AppSettings.load()
    @State private var apiKey = ""
    @State private var keyNote: String?
    @State private var micStatus = PermissionsService.microphone
    @State private var axStatus = PermissionsService.accessibility
    @State private var practiceText = ""
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @ObservedObject private var support = OnDeviceSupport.shared

    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            progress
                .padding(.top, 34)
            Group {
                switch step {
                case .welcome: welcome
                case .permissions: permissions
                case .key: keyStep
                case .practice: practice
                case .done: done
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 44)
            .padding(.top, 22)
            navigation
                .padding(.horizontal, 44)
                .padding(.bottom, 28)
        }
        .frame(width: 560, height: 640)
        .background(TLColor.paper)
        .foregroundStyle(TLColor.ink)
        .tint(TLColor.accent)
        .onReceive(refresh) { _ in
            micStatus = PermissionsService.microphone
            axStatus = PermissionsService.accessibility
        }
        .onAppear {
            apiKey = KeychainStore.read(account: settings.provider.keyAccount) ?? ""
        }
        .task { await support.refresh() }
    }

    // MARK: - Steps

    private var welcome: some View {
        VStack(spacing: 18) {
            MascotView(mood: .listening, level: 0.5, size: 120)
                .frame(height: 170)
            Text("Talk instead of type.")
                .font(.tlRetroTitle(30))
            Text("Hold a key, say what you mean, let go. type-less turns your voice into clean, punctuated "
                 + "text in whatever app you're using. It's free and open source.")
                .font(.tlSans(15))
                .foregroundStyle(TLColor.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("Setup takes about two minutes.")
                .font(.tlSerif(17, italic: true))
                .foregroundStyle(TLColor.accent)
        }
        .frame(maxWidth: .infinity)
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("Two permissions", subtitle: "macOS asks you to approve these once.")
            SettingsUI.permissionRow(
                title: "Microphone",
                detail: "To hear you while you hold the key. Nothing is recorded otherwise.",
                status: micStatus
            ) {
                if micStatus == .notDetermined {
                    PermissionsService.requestMicrophone { _ in micStatus = PermissionsService.microphone }
                } else {
                    PermissionsService.openMicrophoneSettings()
                }
            }
            SettingsUI.permissionRow(
                title: "Accessibility",
                detail: "To notice the shortcut key and type into other apps.",
                status: axStatus
            ) {
                PermissionsService.requestAccessibility()
                PermissionsService.openAccessibilitySettings()
            }
            if axStatus != .granted {
                tip("In System Settings, switch on type-less under Privacy & Security › Accessibility. "
                    + "If it's already on but this still shows a circle, switch it off and on again.")
            }
        }
    }

    /// The on-device plan for the chosen language, when this Mac can dictate by itself.
    private var onDevicePlan: (locale: String, model: OnDeviceSpeechModel)? {
        let plan = EngineRouting.speechPlan(
            language: SpeechLanguage.resolve(settings.language), choice: settings.speechEngine,
            capabilities: support.capabilities, systemLocale: Locale.current.identifier)
        if case .onDevice(let locale, let model) = plan { return (locale, model) }
        return nil
    }

    private var keyStep: some View {
        let preset = settings.provider
        let local = onDevicePlan
        return VStack(alignment: .leading, spacing: 14) {
            if let local {
                title("No key needed", subtitle: "type-less turns speech into text right on this Mac. Your voice never leaves it.")
                onDeviceModelRow(local)
                Text("Optional: add a free \(preset.displayName) key for Hinglish, languages this Mac doesn't cover, "
                     + "and smarter cleanup when Apple Intelligence is off.")
                    .font(.tlSans(13))
                    .foregroundStyle(TLColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                title(preset.needsKey ? "Connect \(preset.displayName)" : "Using \(preset.displayName)",
                      subtitle: preset.needsKey
                        ? "type-less sends your audio to \(preset.displayName) to turn it into text."
                        : "No key needed.")
            }
            if preset == .groq && local == nil {
                tip("Groq is free for personal use. Sign in at console.groq.com, choose API Keys › Create API Key, "
                    + "then copy the key and paste it below.")
            }
            if let page = preset.keyPageURL {
                SettingsUI.outlineButton("Get a \(preset == .groq ? "free " : "")key") { NSWorkspace.shared.open(page) }
            }
            if preset.needsKey || preset == .custom {
                SettingsUI.field("API key", hint: "Stored only in your Mac's Keychain. Never shown or sent anywhere else.") {
                    SecureField(preset.keyPlaceholder, text: $apiKey)
                }
                KeyTestButton(baseURL: settings.baseURL, apiKey: apiKey, requiresKey: preset.needsKey)
            }
            if let keyNote {
                Text(keyNote).font(.tlSans(12)).foregroundStyle(TLColor.plum)
            }
            Text("Prefer OpenAI or running everything on your Mac? Change the provider any time in Settings.")
                .font(.tlSans(12))
                .foregroundStyle(TLColor.faint)
        }
    }

    @ViewBuilder
    private func onDeviceModelRow(_ plan: (locale: String, model: OnDeviceSpeechModel)) -> some View {
        let key = OnDeviceSupport.key(plan.locale, plan.model)
        if let progress = support.downloads[key] {
            Label("Downloading the speech model… \(Int(progress * 100))%", systemImage: "arrow.down.circle")
                .font(.tlSans(13)).foregroundStyle(TLColor.accent)
        } else if support.isInstalled(plan.locale, plan.model) {
            Label("Speech model ready", systemImage: "checkmark.seal.fill")
                .font(.tlSans(13, .medium)).foregroundStyle(TLColor.accent)
        } else {
            HStack(spacing: 10) {
                Label("One-time download of Apple's speech model", systemImage: "arrow.down.circle")
                    .font(.tlSans(13)).foregroundStyle(TLColor.muted)
                SettingsUI.outlineButton("Download") {
                    Task { try? await support.download(plan.locale, plan.model) }
                }
            }
        }
    }

    private var practice: some View {
        let key = settings.trigger.displayName
        let succeeded = !practiceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 14) {
            title("Try it", subtitle: "Click in the box, hold \(key), say a sentence, then let go.")
            HStack(spacing: 10) {
                Text("I'll speak").font(.tlSans(13, .medium)).foregroundStyle(TLColor.muted)
                LanguagePicker(code: Binding(
                    get: { settings.language },
                    set: { code in
                        var saved = AppSettings.load()
                        saved.language = code
                        saved.save()
                        settings.language = code
                    }
                ))
            }
            ZStack(alignment: .topLeading) {
                TextEditor(text: $practiceText)
                    .font(.tlSans(15))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                if practiceText.isEmpty {
                    Text("Try: \u{201C}Hey, this is my first dictation with type-less.\u{201D}")
                        .font(.tlSans(15))
                        .foregroundStyle(TLColor.faint)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }
            .frame(height: 150)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(TLColor.line))

            HStack(spacing: 12) {
                MascotView(mood: succeeded ? .happy : .resting, level: 0, size: 44)
                    .frame(width: 70, height: 60)
                Text(succeeded
                     ? "That's it! It works in any app: Notes, Mail, Slack, your browser."
                     : "Tips: press \u{2318} + \(settings.trigger.shortName) for hands-free mode, Esc to cancel. "
                        + "Select text first and speak an instruction to rewrite it.")
                    .font(.tlSans(13))
                    .foregroundStyle(succeeded ? TLColor.accent : TLColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var done: some View {
        VStack(spacing: 18) {
            MascotView(mood: .happy, level: 0, size: 110)
                .frame(height: 160)
            Text("You're all set.")
                .font(.tlRetroTitle(28))
            Text("type-less lives in your menu bar. Hold \(settings.trigger.displayName) anywhere to talk.")
                .font(.tlSans(15))
                .foregroundStyle(TLColor.muted)
                .multilineTextAlignment(.center)
            SettingsUI.toggle(
                "Open at login",
                detail: "So it's always ready.",
                isOn: Binding(
                    get: { launchAtLogin },
                    set: { enabled in
                        LaunchAtLogin.set(enabled)
                        launchAtLogin = LaunchAtLogin.isEnabled
                    }
                )
            )
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 10).fill(TLColor.card))
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Chrome

    private var progress: some View {
        HStack(spacing: 8) {
            ForEach(Step.allCases, id: \.rawValue) { item in
                Capsule()
                    .fill(item.rawValue <= step.rawValue ? TLColor.accent : TLColor.line)
                    .frame(width: item == step ? 26 : 8, height: 8)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: step)
        .accessibilityElement()
        .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
    }

    private var navigation: some View {
        HStack {
            if step != .welcome && step != .done {
                Button("Back") { move(-1) }
                    .buttonStyle(.plain)
                    .font(.tlSans(14))
                    .foregroundStyle(TLColor.muted)
            }
            Spacer()
            if step == .permissions && !(micStatus == .granted && axStatus == .granted) {
                Button("Skip for now") { move(1) }
                    .buttonStyle(.plain)
                    .font(.tlSans(13))
                    .foregroundStyle(TLColor.faint)
                    .padding(.trailing, 10)
            }
            Button(action: next) {
                Text(primaryTitle)
                    .font(.tlSans(14, .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(TLColor.accent))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(step == .practice ? nil : .defaultAction)
        }
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: return "Get started"
        case .done: return "Start using type-less"
        default: return "Continue"
        }
    }

    private func title(_ text: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text).font(.tlSerif(28, weight: .medium))
            Text(subtitle).font(.tlSans(14)).foregroundStyle(TLColor.muted)
        }
        .padding(.bottom, 4)
    }

    private func tip(_ text: String) -> some View {
        Text(text)
            .font(.tlSans(12.5))
            .foregroundStyle(TLColor.ink.opacity(0.8))
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(TLColor.blush.opacity(0.55)))
    }

    // MARK: - Actions

    private func next() {
        switch step {
        case .key:
            guard saveKey() else { return }
            move(1)
        case .done:
            settings = AppSettings.load()
            settings.hasCompletedOnboarding = true
            settings.save()
            finish()
        default:
            move(1)
        }
    }

    /// Saves the typed key. Leaving it blank is allowed (it can be added in Settings later).
    private func saveKey() -> Bool {
        keyNote = nil
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let account = settings.provider.keyAccount
        guard !trimmed.isEmpty, trimmed != KeychainStore.read(account: account) else { return true }
        if KeychainStore.save(trimmed, account: account) { return true }
        keyNote = "Couldn't save the key to the Keychain. Try again, or add it later in Settings."
        return false
    }

    private func move(_ delta: Int) {
        guard let target = Step(rawValue: step.rawValue + delta) else { return }
        step = target
    }
}
