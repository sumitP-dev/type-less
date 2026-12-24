import AppKit
import Foundation

/// Orchestrates one dictation: shortcut → record → transcribe → clean up → insert.
/// Each stage lives in its own module (Hotkey, Audio, Providers, Insertion); this class only connects them.
@MainActor
final class DictationPipeline: ObservableObject {
    typealias Mode = DictationShortcutStateMachine.Mode

    enum Phase: Equatable {
        case idle
        case recording(Mode)
        case transcribing
        case cleaningUp
        case error(String)

        var label: String {
            switch self {
            case .idle: return "Ready."
            case .recording(.hold): return "Listening…"
            case .recording(.toggle): return "Listening, hands-free…"
            case .transcribing: return "Transcribing…"
            case .cleaningUp: return "Cleaning up…"
            case .error(let message): return message
            }
        }

        var isRecording: Bool {
            if case .recording = self { return true }
            return false
        }
    }

    @Published private(set) var phase: Phase = .idle
    /// Recent input levels (0…1), newest last, for the on-screen waveform.
    @Published private(set) var levels: [Double] = Array(repeating: 0, count: DictationPipeline.levelCount)
    /// Seconds recorded so far.
    @Published private(set) var elapsed: TimeInterval = 0
    /// Kept in memory only, so "Paste Last Dictation" can recover a missed insert.
    @Published private(set) var lastTranscript: String?
    /// A short note shown after insertion, e.g. when cleanup failed and raw text was used.
    @Published private(set) var notice: String?
    /// True when this dictation will rewrite the selected text (Edit Mode).
    @Published private(set) var isEditing = false
    /// Words recognised so far while you speak (on-device engine only), for the live preview.
    @Published private(set) var liveText = ""

    /// Where finished dictations are saved, when history is on.
    var history: HistoryStore?

    var onNeedsSetup: (() -> Void)?
    /// Called when the pipeline ends a recording by itself, so the shortcut logic can reset.
    var onRecordingEndedByApp: (() -> Void)?

    static let levelCount = 28
    /// Hands-free recordings stop by themselves after this long (keeps uploads under provider limits).
    static let maxRecordingDuration: TimeInterval = 10 * 60

    private let recorder = AudioRecorder()
    private let inserter = TextInserter()
    private var isProcessing = false
    private var meterTimer: Timer?
    private var phaseResetWork: DispatchWorkItem?
    private var noticeResetWork: DispatchWorkItem?
    private var contextTask: Task<AppContext, Never>?
    private var recordingSettings: AppSettings?
    /// The on-device transcription running alongside the recording, if this dictation uses one.
    private var liveSession: Task<LiveTranscriptionSession, Error>?
    private var speechPlan: SpeechPlan = .provider

    /// Recordings shorter than this are dropped without calling the provider.
    private let minimumRecordingDuration: TimeInterval = 0.3

    func handle(_ action: DictationShortcutStateMachine.Action) {
        switch action {
        case .none: break
        case .startRecording(let mode): startRecording(mode)
        case .switchToToggle: if phase.isRecording { setPhase(.recording(.toggle)) }
        case .stopAndProcess: stopAndProcess()
        case .cancelRecording: cancelRecording()
        }
    }

    func pasteLastTranscript() {
        guard let lastTranscript, !lastTranscript.isEmpty else { return }
        inserter.paste(lastTranscript)
    }

    // MARK: - Stages

    private func startRecording(_ mode: Mode) {
        guard !isProcessing, !recorder.isRecording else {
            onRecordingEndedByApp?()
            return
        }
        guard PermissionsService.microphone == .granted else {
            onRecordingEndedByApp?()
            if PermissionsService.microphone == .notDetermined {
                PermissionsService.requestMicrophone { _ in }
            } else {
                show(error: "type-less needs microphone access. Allow it in Settings.")
                onNeedsSetup?()
            }
            return
        }
        let settings = AppSettings.load()
        let plan = EngineRouting.speechPlan(
            language: SpeechLanguage.resolve(settings.language), choice: settings.speechEngine,
            capabilities: OnDeviceSupport.shared.capabilities, systemLocale: Locale.current.identifier
        )
        if case .unavailable(let message) = plan {
            onRecordingEndedByApp?()
            show(error: message)
            return
        }
        if plan == .provider && !DictationPipeline.hasProvider(settings) {
            onRecordingEndedByApp?()
            show(error: ProviderError.missingAPIKey.localizedDescription)
            onNeedsSetup?()
            return
        }
        do {
            try recorder.start()
        } catch {
            onRecordingEndedByApp?()
            show(error: error.localizedDescription)
            return
        }
        speechPlan = plan
        liveText = ""
        if case .onDevice(let locale, let model) = plan {
            liveSession = Task { [weak self] in
                try await OnDeviceSupport.startSession(
                    locale: locale, model: model, vocabulary: settings.vocabulary,
                    onText: { text in Task { @MainActor in self?.liveText = text } }
                )
            }
        }
        noticeResetWork?.cancel()
        notice = nil
        isEditing = false
        recordingSettings = settings
        setPhase(.recording(mode))
        startMetering()
        captureContext(settings)
    }

    /// Reads the current app while you talk (off the main thread, so Inky never stutters).
    /// If text is selected and Edit Mode is on, this dictation becomes an edit.
    private func captureContext(_ settings: AppSettings) {
        let includeText = settings.useContext && settings.cleanupEnabled
        let includeSelection = settings.editModeEnabled
        let task = Task.detached(priority: .userInitiated) {
            AppContextReader.capture(includeNearbyText: includeText, includeSelection: includeSelection)
        }
        contextTask = task
        Task { @MainActor in
            let context = await task.value
            guard contextTask == task, phase.isRecording else { return }
            isEditing = EditService.shouldEdit(selectedText: context.selectedText, enabled: settings.editModeEnabled)
        }
    }

    /// The provider (Groq by default) can be used: it has a key, or needs none.
    static func hasProvider(_ settings: AppSettings) -> Bool {
        !settings.provider.needsKey || KeychainStore.read(account: settings.provider.keyAccount) != nil
    }

    private func cancelLiveSession() {
        if let session = liveSession {
            Task { try? await session.value.cancel() }
        }
        liveSession = nil
        liveText = ""
    }

    private func cancelRecording() {
        guard recorder.isRecording else { return }
        stopMetering()
        cancelLiveSession()
        recorder.cancel()
        contextTask = nil
        isEditing = false
        setPhase(.idle)
    }

    private func stopAndProcess() {
        guard recorder.isRecording else { return }
        stopMetering()
        let recording: (url: URL, duration: TimeInterval)
        do {
            recording = try recorder.stop()
        } catch {
            cancelLiveSession()
            setPhase(.idle)
            return
        }
        guard recording.duration >= minimumRecordingDuration else {
            cancelLiveSession()
            AudioRecorder.discard(recording.url)
            contextTask = nil
            setPhase(.idle)
            return
        }

        isProcessing = true
        let settings = recordingSettings ?? AppSettings.load()
        let apiKey = KeychainStore.read(account: settings.provider.keyAccount) ?? ""
        let pendingContext = contextTask
        let session = liveSession
        let plan = speechPlan
        contextTask = nil
        liveSession = nil

        Task { @MainActor in
            defer {
                AudioRecorder.discard(recording.url)
                isProcessing = false
                isEditing = false
                liveText = ""
            }
            do {
                setPhase(.transcribing)
                let context = await pendingContext?.value ?? .empty
                let editing = EditService.shouldEdit(selectedText: context.selectedText, enabled: settings.editModeEnabled)
                isEditing = editing
                let language = SpeechLanguage.resolve(settings.language)
                let jobs = ProviderJobs(settings: settings, apiKey: apiKey, language: language)

                let raw = try await transcribe(
                    session: session, plan: plan, settings: settings, jobs: jobs, audio: recording.url)
                guard !raw.isEmpty else {
                    showNotice("Didn't catch any words.")
                    return
                }

                let cleanup = EngineRouting.cleanupPlan(
                    language: language, choice: settings.cleanupEngine,
                    capabilities: OnDeviceSupport.shared.capabilities,
                    systemLocale: Locale.current.identifier, hasProvider: DictationPipeline.hasProvider(settings)
                )
                let finalText: String
                if editing {
                    setPhase(.cleaningUp)
                    finalText = try await rewrite(
                        selection: context.selectedText, instruction: raw, plan: cleanup, settings: settings,
                        jobs: jobs, context: settings.useContext ? context : .empty)
                } else if settings.cleanupEnabled && cleanup != .none {
                    setPhase(.cleaningUp)
                    finalText = await clean(raw, plan: cleanup, settings: settings, jobs: jobs, context: context)
                } else {
                    finalText = raw
                }

                guard !finalText.isEmpty else {
                    showNotice("Only filler words, so nothing was typed.")
                    return
                }
                lastTranscript = finalText
                // In Edit Mode the selection is still highlighted, so inserting replaces it.
                let method = inserter.insert(finalText, preferDirect: settings.insertDirectly)
                if method == .unverified {
                    notice = "Couldn't confirm the text landed. Use Paste Last Dictation if it's missing."
                }
                if settings.keepHistory {
                    history?.add(HistoryEntry(
                        date: Date(), kind: editing ? .edit : .dictation, appName: context.appName,
                        spoken: raw, result: finalText, duration: recording.duration
                    ))
                }
                if let notice { showNotice(notice) } else { setPhase(.idle) }
            } catch {
                show(error: error.localizedDescription)
            }
        }
    }

    // MARK: - Engines

    /// Provider calls for one dictation (Groq by default).
    private struct ProviderJobs {
        let settings: AppSettings
        let apiKey: String
        let language: SpeechLanguage

        func transcribe(_ audio: URL) async throws -> String {
            let client = try APIClient(
                baseURLString: settings.effectiveTranscriptionBaseURL, apiKey: apiKey,
                requiresKey: settings.provider.needsKey, timeout: settings.transcriptionTimeout
            )
            return try await TranscriptionService(
                client: client, model: settings.transcriptionModel, language: language.whisperCode ?? "",
                vocabulary: settings.vocabulary, styleSample: language.whisperStyleSample
            ).transcribe(fileURL: audio)
        }

        func llmClient() throws -> APIClient {
            try APIClient(
                baseURLString: settings.baseURL, apiKey: apiKey,
                requiresKey: settings.provider.needsKey, timeout: settings.cleanupTimeout
            )
        }
    }

    /// On this Mac when the plan says so; if that fails and Auto allows it, the provider gets the same
    /// recording, so nothing you said is lost.
    private func transcribe(
        session: Task<LiveTranscriptionSession, Error>?, plan: SpeechPlan, settings: AppSettings,
        jobs: ProviderJobs, audio: URL
    ) async throws -> String {
        guard let session else { return try await jobs.transcribe(audio) }
        do {
            return try await session.value.finish()
        } catch {
            let needsDownload = (error as? OnDeviceError) == .needsDownload
            if needsDownload, case .onDevice(let locale, let model) = plan {
                Task { try? await OnDeviceSupport.shared.download(locale, model) }
            }
            let canFallBack = settings.speechEngine == .auto && DictationPipeline.hasProvider(settings)
            guard canFallBack else {
                if needsDownload {
                    throw OnDeviceError.needsDownloadNow(SpeechLanguage.resolve(settings.language).englishName)
                }
                throw error
            }
            notice = needsDownload
                ? "Downloading the on-device speech model; \(settings.provider.displayName) was used this time."
                : "On-device transcription failed; \(settings.provider.displayName) was used instead."
            return try await jobs.transcribe(audio)
        }
    }

    /// Cleanup is a nice-to-have: if every option fails, your exact words are typed.
    private func clean(
        _ raw: String, plan: CleanupPlan, settings: AppSettings, jobs: ProviderJobs, context: AppContext
    ) async -> String {
        if plan == .onDevice {
            let prompt = CleanupService.prompts(
                rawTranscript: raw, vocabulary: settings.vocabulary, context: context, language: jobs.language)
            if let text = try? await OnDeviceSupport.complete(system: prompt.system, user: prompt.user, temperature: 0) {
                return TranscriptSanitizer.cleanedOutput(text)
            }
            guard settings.cleanupEngine == .auto, DictationPipeline.hasProvider(settings) else {
                notice = "On-device cleanup failed, so your exact words were used."
                return raw
            }
        }
        do {
            return try await CleanupService(
                client: try jobs.llmClient(), model: settings.cleanupModel,
                vocabulary: settings.vocabulary, context: context, language: jobs.language
            ).clean(raw)
        } catch {
            notice = "Cleanup failed, so your exact words were used."
            return raw
        }
    }

    private func rewrite(
        selection: String, instruction: String, plan: CleanupPlan, settings: AppSettings,
        jobs: ProviderJobs, context: AppContext
    ) async throws -> String {
        switch plan {
        case .none:
            throw OnDeviceError.editNeedsModel
        case .onDevice:
            let prompt = EditService.prompts(
                selection: selection, instruction: instruction, vocabulary: settings.vocabulary, context: context)
            do {
                let text = EditService.sanitize(try await OnDeviceSupport.complete(
                    system: prompt.system, user: prompt.user, temperature: EditService.temperature))
                if !text.isEmpty { return text }
            } catch {
                guard settings.cleanupEngine == .auto, DictationPipeline.hasProvider(settings) else { throw error }
            }
            guard DictationPipeline.hasProvider(settings) else { throw ProviderError.emptyResponse }
            fallthrough
        case .provider:
            return try await EditService(
                client: try jobs.llmClient(), model: settings.cleanupModel,
                vocabulary: settings.vocabulary, context: context
            ).rewrite(selection: selection, instruction: instruction)
        }
    }

    // MARK: - Metering

    private func startMetering() {
        levels = Array(repeating: 0, count: DictationPipeline.levelCount)
        elapsed = 0
        meterTimer?.invalidate()
        meterTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickMeter() }
        }
    }

    private func stopMetering() {
        meterTimer?.invalidate()
        meterTimer = nil
    }

    private func tickMeter() {
        guard recorder.isRecording else { return }
        levels.removeFirst()
        levels.append(recorder.currentLevel())
        elapsed = recorder.elapsed
        if elapsed >= DictationPipeline.maxRecordingDuration {
            onRecordingEndedByApp?()
            stopAndProcess()
        }
    }

    // MARK: - Phase

    private func setPhase(_ newPhase: Phase) {
        phaseResetWork?.cancel()
        phase = newPhase
    }

    private func show(error message: String) {
        setPhase(.error(message))
        returnToIdle(after: 6)
    }

    /// Shows a short note in the indicator, then returns to idle.
    private func showNotice(_ message: String) {
        notice = message
        setPhase(.idle)
        noticeResetWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.notice = nil }
        }
        noticeResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: work)
    }

    private func returnToIdle(after seconds: TimeInterval) {
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                if case .error = self?.phase { self?.phase = .idle }
            }
        }
        phaseResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}
