import AVFoundation
import Foundation

enum AudioRecorderError: LocalizedError {
    case couldNotStart
    case notRecording

    var errorDescription: String? {
        switch self {
        case .couldNotStart: return "The microphone couldn't start. Check the input device and microphone permission."
        case .notRecording: return "Nothing was being recorded."
        }
    }
}

/// Records the default microphone to a 16 kHz mono 16-bit WAV in a private temp folder.
/// That format is what Whisper uses internally, and keeps uploads small (~32 KB/s).
final class AudioRecorder: NSObject, AVAudioRecorderDelegate {
    private var recorder: AVAudioRecorder?
    private var currentURL: URL?

    static let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: 16_000,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false
    ]

    var isRecording: Bool { recorder?.isRecording ?? false }

    /// Seconds recorded so far.
    var elapsed: TimeInterval { recorder?.currentTime ?? 0 }

    /// Current input loudness from 0 (silence) to 1 (loud), for the on-screen waveform.
    func currentLevel() -> Double {
        guard let recorder, recorder.isRecording else { return 0 }
        recorder.updateMeters()
        return AudioRecorder.normalizedLevel(decibels: Double(recorder.averagePower(forChannel: 0)))
    }

    /// Maps average power in dBFS (-160…0) to 0…1, treating anything under -50 dB as silence.
    static func normalizedLevel(decibels: Double, floor: Double = -50) -> Double {
        guard decibels.isFinite, decibels > floor else { return 0 }
        return min(1, (decibels - floor) / -floor)
    }

    func start() throws {
        cancel()
        let url = try AudioRecorder.makeRecordingURL()
        let recorder = try AVAudioRecorder(url: url, settings: AudioRecorder.settings)
        recorder.delegate = self
        recorder.isMeteringEnabled = true
        guard recorder.prepareToRecord(), recorder.record() else {
            try? FileManager.default.removeItem(at: url)
            throw AudioRecorderError.couldNotStart
        }
        self.recorder = recorder
        self.currentURL = url
    }

    /// Stops and returns the finished file and its duration. The caller deletes it when done.
    func stop() throws -> (url: URL, duration: TimeInterval) {
        guard let recorder, let url = currentURL else { throw AudioRecorderError.notRecording }
        let duration = recorder.currentTime
        recorder.stop()
        self.recorder = nil
        self.currentURL = nil
        return (url, duration)
    }

    /// Stops and throws the recording away.
    func cancel() {
        recorder?.stop()
        if let currentURL { try? FileManager.default.removeItem(at: currentURL) }
        recorder = nil
        currentURL = nil
    }

    static func discard(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    private static func makeRecordingURL() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("type-less-recordings", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return dir.appendingPathComponent("\(UUID().uuidString).wav")
    }
}
