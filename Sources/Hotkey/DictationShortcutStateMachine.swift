import Foundation

/// Pure shortcut logic for hold-to-talk and tap-to-toggle. No AppKit, so it is fully unit-tested.
///
/// - Hold the trigger: records while held, processes on release. Holds under `minimumHold` are ignored.
/// - Command + trigger: starts a hands-free (toggle) recording. Tap the trigger again to stop.
/// - Press Command while holding: latches the hold into toggle mode, so you can let go.
/// - Any other key while holding: you meant Fn+Arrow etc., so the recording is cancelled.
/// - Esc during any recording: cancels it.
struct DictationShortcutStateMachine {
    enum Input: Equatable {
        case triggerDown(at: TimeInterval, commandHeld: Bool)
        case triggerUp(at: TimeInterval)
        case commandDown
        case otherKeyDown
        case escape
        case reset
    }

    enum Action: Equatable {
        case none
        case startRecording(Mode)
        case switchToToggle
        case stopAndProcess
        case cancelRecording
    }

    enum Mode: Equatable {
        case hold
        case toggle
    }

    enum State: Equatable {
        case idle
        /// Hold mode, trigger down.
        case holding(since: TimeInterval)
        /// Toggle started or latched; waiting for the trigger to come up.
        case toggleStarting
        /// Hands-free recording in progress.
        case toggled
        /// Trigger pressed again during toggle; stops on release.
        case toggleStopping
        /// A chord cancelled the recording; ignore input until the trigger comes up.
        case chordCancelled
    }

    var minimumHold: TimeInterval = 0.3
    private(set) var state: State = .idle

    var isRecording: Bool {
        switch state {
        case .holding, .toggleStarting, .toggled, .toggleStopping: return true
        case .idle, .chordCancelled: return false
        }
    }

    /// Forget everything without emitting an action (the app already ended the recording).
    mutating func forceIdle() {
        state = .idle
    }

    mutating func handle(_ input: Input) -> Action {
        if input == .escape {
            guard isRecording else { return .none }
            // If the trigger is still physically down, wait for its release before accepting new input.
            state = state == .toggled ? .idle : .chordCancelled
            return .cancelRecording
        }

        switch (state, input) {
        // Idle
        case (.idle, .triggerDown(let time, let commandHeld)):
            if commandHeld {
                state = .toggleStarting
                return .startRecording(.toggle)
            }
            state = .holding(since: time)
            return .startRecording(.hold)

        // Hold mode
        case (.holding(let since), .triggerUp(let time)):
            state = .idle
            return time - since >= minimumHold ? .stopAndProcess : .cancelRecording
        case (.holding, .commandDown):
            state = .toggleStarting
            return .switchToToggle
        case (.holding, .otherKeyDown):
            state = .chordCancelled
            return .cancelRecording

        // Toggle mode
        case (.toggleStarting, .triggerUp):
            state = .toggled
            return .none
        case (.toggled, .triggerDown):
            state = .toggleStopping
            return .none
        case (.toggleStopping, .triggerUp):
            state = .idle
            return .stopAndProcess

        // Cancelled chord
        case (.chordCancelled, .triggerUp):
            state = .idle
            return .none

        // Reset
        case (_, .reset):
            let wasRecording = isRecording
            state = .idle
            return wasRecording ? .cancelRecording : .none

        default:
            // Typing during a hands-free recording, repeats, stray releases: ignore.
            return .none
        }
    }
}
