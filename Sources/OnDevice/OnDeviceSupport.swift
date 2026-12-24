import AVFoundation
import Foundation
#if canImport(FoundationModels)
import FoundationModels
import Speech
#endif

/// A live, on-device transcription that started with the recording.
protocol LiveTranscriptionSession: AnyObject {
    /// Stops listening and returns the final text.
    func finish() async throws -> String
    func cancel() async
}

enum OnDeviceError: LocalizedError, Equatable {
    case unsupported
    case needsDownload
    case noAudioFormat
    case microphone(String)
    case cleanupUnavailable
    case needsDownloadNow(String)
    case editNeedsModel

    var errorDescription: String? {
        switch self {
        case .unsupported: return "On-device dictation needs macOS 26 or later."
        case .needsDownload: return "The on-device speech model for this language isn't downloaded yet."
        case .noAudioFormat: return "The on-device speech model can't use this microphone's audio."
        case .microphone(let detail): return "Couldn't listen to the microphone: \(detail)"
        case .cleanupUnavailable: return "On-device cleanup isn't available on this Mac."
        case .needsDownloadNow(let language):
            return "Downloading the on-device speech model for \(language) (one time). Try again in a minute."
        case .editNeedsModel:
            return "Edit Mode needs Apple Intelligence or a provider key. Set one up in Settings."
        }
    }
}

/// Everything type-less does with Apple's on-device models (macOS 26+): what this Mac supports,
/// downloading speech models, live transcription and on-device cleanup. Older systems and builds
/// made with an older SDK get the `.none` capabilities and simply use the provider.
@MainActor
final class OnDeviceSupport: ObservableObject {
    static let shared = OnDeviceSupport()

    @Published private(set) var capabilities: OnDeviceCapabilities = .none
    /// "model:locale" keys of speech models already on this Mac.
    @Published private(set) var installed: Set<String> = []
    /// "model:locale" → download progress (0…1) for models downloading now.
    @Published private(set) var downloads: [String: Double] = [:]

    static func key(_ locale: String, _ model: OnDeviceSpeechModel) -> String { "\(model.rawValue):\(locale)" }

    func isInstalled(_ locale: String, _ model: OnDeviceSpeechModel) -> Bool {
        installed.contains(OnDeviceSupport.key(locale, model))
    }

    /// Re-reads what this Mac supports. Cheap; called at launch and when Settings opens.
    func refresh() async {
        #if canImport(FoundationModels)
        guard #available(macOS 26, *) else { return }
        var caps = OnDeviceCapabilities()
        if SpeechTranscriber.isAvailable {
            caps.transcriberLocales = await SpeechTranscriber.supportedLocales.map { $0.identifier(.bcp47) }
        }
        caps.dictationLocales = await DictationTranscriber.supportedLocales.map { $0.identifier(.bcp47) }
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available: caps.llm = .available
        case .unavailable(.appleIntelligenceNotEnabled): caps.llm = .appleIntelligenceOff
        case .unavailable(.modelNotReady): caps.llm = .notReady
        case .unavailable: caps.llm = .unsupportedMac
        }
        caps.llmLanguages = Set(model.supportedLanguages.compactMap { $0.languageCode?.identifier })

        var keys = Set<String>()
        for locale in await SpeechTranscriber.installedLocales {
            keys.insert(OnDeviceSupport.key(locale.identifier(.bcp47), .transcriber))
        }
        for locale in await DictationTranscriber.installedLocales {
            keys.insert(OnDeviceSupport.key(locale.identifier(.bcp47), .dictation))
        }
        capabilities = caps
        installed = keys
        #endif
    }

    /// Downloads a speech model (once per language; macOS manages the storage).
    func download(_ locale: String, _ model: OnDeviceSpeechModel) async throws {
        #if canImport(FoundationModels)
        guard #available(macOS 26, *) else { throw OnDeviceError.unsupported }
        let key = OnDeviceSupport.key(locale, model)
        guard downloads[key] == nil else { return }
        let module = OnDeviceSupport.makeModule(locale: Locale(identifier: locale), model: model, live: false)
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [module.module]) else {
            installed.insert(key)
            return
        }
        downloads[key] = 0
        defer { downloads[key] = nil }
        let progress = request.progress
        let observer = progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            let fraction = progress.fractionCompleted
            Task { @MainActor in self?.downloads[key] = fraction }
        }
        defer { observer.invalidate() }
        try await request.downloadAndInstall()
        installed.insert(key)
        #else
        throw OnDeviceError.unsupported
        #endif
    }

    /// Starts listening right away and transcribing on this Mac. `onText` receives the live text
    /// (finished words plus the guess for the words being spoken) as it changes.
    static func startSession(
        locale: String, model: OnDeviceSpeechModel, vocabulary: [String],
        onText: @escaping @Sendable (String) -> Void
    ) async throws -> LiveTranscriptionSession {
        #if canImport(FoundationModels)
        guard #available(macOS 26, *) else { throw OnDeviceError.unsupported }
        let session = AppleLiveSession(locale: Locale(identifier: locale), model: model, vocabulary: vocabulary, onText: onText)
        try await session.start()
        return session
        #else
        throw OnDeviceError.unsupported
        #endif
    }

    /// Runs a prompt on Apple's on-device language model (cleanup and Edit Mode).
    static func complete(system: String, user: String, temperature: Double) async throws -> String {
        #if canImport(FoundationModels)
        guard #available(macOS 26, *) else { throw OnDeviceError.cleanupUnavailable }
        guard SystemLanguageModel.default.isAvailable else { throw OnDeviceError.cleanupUnavailable }
        let session = LanguageModelSession(instructions: system)
        let response = try await session.respond(to: user, options: GenerationOptions(temperature: temperature))
        return response.content
        #else
        throw OnDeviceError.cleanupUnavailable
        #endif
    }

    #if canImport(FoundationModels)
    /// A speech module plus a way to read its results, for either of Apple's two models.
    @available(macOS 26, *)
    struct Module {
        let module: any SpeechModule
        /// Streams (text, isFinal) pairs until the analysis finishes.
        let results: @Sendable () -> AsyncThrowingStream<(String, Bool), Error>
    }

    @available(macOS 26, *)
    nonisolated static func makeModule(locale: Locale, model: OnDeviceSpeechModel, live: Bool) -> Module {
        switch model {
        case .transcriber:
            let module = SpeechTranscriber(
                locale: locale, transcriptionOptions: [],
                reportingOptions: live ? [.volatileResults, .fastResults] : [], attributeOptions: [])
            return Module(module: module, results: { stream(module.results) { (String($0.text.characters), $0.isFinal) } })
        case .dictation:
            let module = DictationTranscriber(
                locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
                reportingOptions: live ? [.volatileResults] : [], attributeOptions: [])
            return Module(module: module, results: { stream(module.results) { (String($0.text.characters), $0.isFinal) } })
        }
    }

    @available(macOS 26, *)
    nonisolated private static func stream<S: AsyncSequence & Sendable>(
        _ sequence: S, _ map: @escaping @Sendable (S.Element) -> (String, Bool)
    ) -> AsyncThrowingStream<(String, Bool), Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await element in sequence { continuation.yield(map(element)) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
    #endif
}

#if canImport(FoundationModels)
/// Microphone → format conversion → SpeechAnalyzer, with live results.
@available(macOS 26, *)
private final class AppleLiveSession: LiveTranscriptionSession, @unchecked Sendable {
    private let locale: Locale
    private let model: OnDeviceSpeechModel
    private let vocabulary: [String]
    private let onText: @Sendable (String) -> Void

    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<String, Error>?

    init(locale: Locale, model: OnDeviceSpeechModel, vocabulary: [String], onText: @escaping @Sendable (String) -> Void) {
        self.locale = locale
        self.model = model
        self.vocabulary = vocabulary
        self.onText = onText
    }

    func start() async throws {
        let module = OnDeviceSupport.makeModule(locale: locale, model: model, live: true)
        if try await AssetInventory.assetInstallationRequest(supporting: [module.module]) != nil {
            throw OnDeviceError.needsDownload
        }
        guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module.module]) else {
            throw OnDeviceError.noAudioFormat
        }

        // Start the microphone first: audio queues in the stream while the analyzer warms up,
        // so the first words aren't lost.
        let (input, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        self.continuation = continuation
        try startMicrophone(into: continuation, target: target)

        let onText = self.onText
        let results = module.results
        resultsTask = Task {
            var finished = ""
            var guess = ""
            for try await (text, isFinal) in results() {
                if isFinal {
                    finished += text
                    guess = ""
                } else {
                    guess = text
                }
                onText(finished + guess)
            }
            return (finished + guess).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let analyzer = SpeechAnalyzer(modules: [module.module])
        self.analyzer = analyzer
        if !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = vocabulary
            try? await analyzer.setContext(context) // vocabulary is a hint; never fatal
        }
        try await analyzer.start(inputSequence: input)
    }

    private func startMicrophone(into continuation: AsyncStream<AnalyzerInput>.Continuation, target: AVAudioFormat) throws {
        let inputNode = engine.inputNode
        let source = inputNode.outputFormat(forBus: 0)
        guard source.sampleRate > 0, let converter = AVAudioConverter(from: source, to: target) else {
            throw OnDeviceError.noAudioFormat
        }
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: source) { buffer, _ in
            guard let converted = AppleLiveSession.convert(buffer, with: converter, to: target) else { return }
            continuation.yield(AnalyzerInput(buffer: converted))
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            throw OnDeviceError.microphone(error.localizedDescription)
        }
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if supplied {
                inputStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, error == nil, output.frameLength > 0 else { return nil }
        return output
    }

    private func stopMicrophone() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        continuation?.finish()
        continuation = nil
    }

    func finish() async throws -> String {
        stopMicrophone()
        try await analyzer?.finalizeAndFinishThroughEndOfInput()
        return try await resultsTask?.value ?? ""
    }

    func cancel() async {
        stopMicrophone()
        await analyzer?.cancelAndFinishNow()
        resultsTask?.cancel()
    }
}
#endif
