import Foundation

/// The key you hold to dictate. Pure data: key codes and modifier-flag bits, no AppKit.
enum ShortcutTrigger: String, CaseIterable, Identifiable {
    case fn
    case rightOption
    case rightCommand
    case rightControl

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fn: return "Fn (\u{1F310})"
        case .rightOption: return "Right Option \u{2325}"
        case .rightCommand: return "Right Command \u{2318}"
        case .rightControl: return "Right Control \u{2303}"
        }
    }

    /// Short label for hints, e.g. "Fn".
    var shortName: String {
        switch self {
        case .fn: return "Fn"
        case .rightOption: return "Right \u{2325}"
        case .rightCommand: return "Right \u{2318}"
        case .rightControl: return "Right \u{2303}"
        }
    }

    /// Virtual key code reported in flagsChanged events.
    var keyCode: Int64 {
        switch self {
        case .fn: return 63
        case .rightOption: return 61
        case .rightCommand: return 54
        case .rightControl: return 62
        }
    }

    /// Bit in CGEventFlags.rawValue that is set while this exact key is down.
    /// Right-side keys use the device-dependent bits from IOLLEvent.h.
    var flagMask: UInt64 {
        switch self {
        case .fn: return 0x0080_0000          // kCGEventFlagMaskSecondaryFn
        case .rightOption: return 0x0000_0040 // NX_DEVICERALTKEYMASK
        case .rightCommand: return 0x0000_0010 // NX_DEVICERCMDKEYMASK
        case .rightControl: return 0x0000_2000 // NX_DEVICERCTLKEYMASK
        }
    }

    func isDown(rawFlags: UInt64) -> Bool {
        rawFlags & flagMask != 0
    }

    /// Whether a Command key other than this trigger is held (used for Cmd+trigger = toggle).
    func isOtherCommandHeld(rawFlags: UInt64) -> Bool {
        let leftCommand: UInt64 = 0x0000_0008  // NX_DEVICELCMDKEYMASK
        let rightCommand: UInt64 = 0x0000_0010 // NX_DEVICERCMDKEYMASK
        let mask = self == .rightCommand ? leftCommand : (leftCommand | rightCommand)
        return rawFlags & mask != 0
    }
}
