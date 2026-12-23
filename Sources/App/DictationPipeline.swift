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
        if settings.provider.needsKey && KeychainStore.read(account: settings.provider.keyAccount) == nil {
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

    private func cancelRecording() {
        guard recorder.isRecording else { return }
        stopMetering()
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
            setPhase(.idle)
            return
        }
        guard recording.duration >= minimumRecordingDuration else {
            AudioRecorder.discard(recording.url)
            contextTask = nil
            setPhase(.idle)
            return
        }

        isProcessing = true
        let settings = recordingSettings ?? AppSettings.load()
        let apiKey = KeychainStore.read(account: settings.provider.keyAccount) ?? ""
        let pendingContext = contextTask
        contextTask = nil

        Task { @MainActor in
            defer {
                AudioRecorder.discard(recording.url)
                isProcessing = false
                isEditing = false
            }
            do {
                setPhase(.transcribing)
                let context = await pendingContext?.value ?? .empty
                let editing = EditService.shouldEdit(selectedText: context.selectedText, enabled: settings.editModeEnabled)
                isEditing = editing

                let transcriptionClient = try APIClient(
                    baseURLString: settings.effectiveTranscriptionBaseURL, apiKey: apiKey,
                    requiresKey: settings.provider.needsKey, timeout: settings.transcriptionTimeout
                )
                let language = SpeechLanguage.resolve(settings.language)
                let raw = try await TranscriptionService(
                    client: transcriptionClient,
                    model: settings.transcriptionModel,
                    language: language.whisperCode ?? "",
                    vocabulary: settings.vocabulary,
                    styleSample: language.whisperStyleSample
                ).transcribe(fileURL: recording.url)
                guard !raw.isEmpty else {
                    showNotice("Didn't catch any words.")
                    return
                }

                let llmClient = try APIClient(
                    baseURLString: settings.baseURL, apiKey: apiKey,
                    requiresKey: settings.provider.needsKey, timeout: settings.cleanupTimeout
                )
                let finalText: String
                if editing {
                    setPhase(.cleaningUp)
                    finalText = try await EditService(
                        client: llmClient, model: settings.cleanupModel,
                        vocabulary: settings.vocabulary, context: settings.useContext ? context : .empty
                    ).rewrite(selection: context.selectedText, instruction: raw)
                } else if settings.cleanupEnabled {
                    setPhase(.cleaningUp)
                    do {
                        finalText = try await CleanupService(
                            client: llmClient, model: settings.cleanupModel,
                            vocabulary: settings.vocabulary, context: context, language: language
                        ).clean(raw)
                    } catch {
                        // Cleanup is a nice-to-have: if it fails, still insert the raw words.
                        finalText = raw
                        notice = "Cleanup failed, so your exact words were used."
                    }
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
