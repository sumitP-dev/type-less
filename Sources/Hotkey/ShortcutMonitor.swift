import AppKit
import CoreGraphics

enum ShortcutMonitorError: LocalizedError {
    case eventTapUnavailable

    var errorDescription: String? {
        "Couldn't watch the keyboard. Give type-less Accessibility permission in System Settings, then reopen it."
    }
}

/// Watches the chosen trigger key system-wide with a CGEvent tap and feeds DictationShortcutStateMachine.
/// Events pass through unchanged, except Esc when it cancels a recording.
final class ShortcutMonitor {
    var onAction: ((DictationShortcutStateMachine.Action) -> Void)?

    private(set) var trigger: ShortcutTrigger = .fn
    private var machine = DictationShortcutStateMachine()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var triggerIsDown = false
    private var lastFlags: UInt64 = 0

    private static let escapeKeyCode: Int64 = 53
    private static let commandBits: UInt64 = 0x08 | 0x10            // left, right Command
    private static let otherModifierBits: UInt64 = 0x02 | 0x04 |    // left, right Shift
        0x20 | 0x40 |                                                // left, right Option
        0x01 | 0x2000                                                // left, right Control

    var isRunning: Bool { eventTap != nil }

    func configure(trigger: ShortcutTrigger) {
        guard trigger != self.trigger else { return }
        self.trigger = trigger
        triggerIsDown = false
        emit(machine.handle(.reset))
    }

    /// Call when the app ends a recording on its own (auto-stop, start failure).
    func resetState() {
        machine.forceIdle()
    }

    func start() throws {
        stop()
        let mask = [CGEventType.flagsChanged, .keyDown].reduce(CGEventMask(0)) {
            $0 | (CGEventMask(1) << $1.rawValue)
        }
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<ShortcutMonitor>.fromOpaque(userInfo).takeUnretainedValue()
            let consume = monitor.handle(type: type, event: event)
            return consume ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            throw ShortcutMonitorError.eventTapUnavailable
        }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            throw ShortcutMonitorError.eventTapUnavailable
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
    }

    func stop() {
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let eventTap { CFMachPortInvalidate(eventTap) }
        runLoopSource = nil
        eventTap = nil
        triggerIsDown = false
        emit(machine.handle(.reset))
    }

    deinit {
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let eventTap { CFMachPortInvalidate(eventTap) }
    }

    /// Returns true to swallow the event.
    private func handle(type: CGEventType, event: CGEvent) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            triggerIsDown = false
            emit(machine.handle(.reset))
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
            return false

        case .flagsChanged:
            let raw = event.flags.rawValue
            defer { lastFlags = raw }
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)

            if keyCode == trigger.keyCode {
                let down = trigger.isDown(rawFlags: raw)
                guard down != triggerIsDown else { return false }
                triggerIsDown = down
                emit(machine.handle(down
                    ? .triggerDown(at: now, commandHeld: trigger.isOtherCommandHeld(rawFlags: raw))
                    : .triggerUp(at: now)))
                return false
            }

            guard triggerIsDown else { return false }
            let newlyPressed = raw & ~lastFlags & ~trigger.flagMask
            if newlyPressed & ShortcutMonitor.commandBits != 0 {
                emit(machine.handle(.commandDown))
            } else if newlyPressed & ShortcutMonitor.otherModifierBits != 0 {
                emit(machine.handle(.otherKeyDown))
            }
            return false

        case .keyDown:
            if event.getIntegerValueField(.keyboardEventKeycode) == ShortcutMonitor.escapeKeyCode {
                let action = machine.handle(.escape)
                emit(action)
                return action == .cancelRecording
            }
            if triggerIsDown { emit(machine.handle(.otherKeyDown)) }
            return false

        default:
            return false
        }
    }

    private func emit(_ action: DictationShortcutStateMachine.Action) {
        guard action != .none else { return }
        onAction?(action)
    }
}
