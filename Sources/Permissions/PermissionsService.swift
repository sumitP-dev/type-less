import AppKit
import ApplicationServices
import AVFoundation

/// Checks and requests the two permissions type-less needs:
/// - Microphone: to record.
/// - Accessibility: to watch the Fn key and to press Cmd+V for you.
enum PermissionsService {
    enum Status: Equatable {
        case granted
        case notDetermined
        case denied
    }

    static var microphone: Status {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    static var accessibility: Status {
        AXIsProcessTrusted() ? .granted : .denied
    }

    static var allGranted: Bool {
        microphone == .granted && accessibility == .granted
    }

    static func requestMicrophone(completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    /// Shows the system prompt that points the user to System Settings › Accessibility.
    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openMicrophoneSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
    }

    static func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    private static func open(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }
}
