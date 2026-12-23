import Foundation

enum ShortcutTests {
    typealias Machine = DictationShortcutStateMachine

    static func run() {
        holdLongEnoughProcesses()
        shortTapCancels()
        chordCancelsAndIgnoresUntilRelease()
        commandTriggerStartsToggle()
        commandWhileHoldingLatchesToggle()
        typingDuringToggleIsIgnored()
        escapeCancelsEveryRecordingKind()
        escapeWhenIdlePassesThrough()
        resetAndForceIdle()
        triggerFlagBits()
    }

    static func holdLongEnoughProcesses() {
        var machine = Machine()
        expectEqual(machine.handle(.triggerDown(at: 10, commandHeld: false)), .startRecording(.hold))
        expectEqual(machine.handle(.triggerUp(at: 11.2)), .stopAndProcess)
        expectEqual(machine.state, .idle)
    }

    static func shortTapCancels() {
        var machine = Machine()
        _ = machine.handle(.triggerDown(at: 10, commandHeld: false))
        expectEqual(machine.handle(.triggerUp(at: 10.1)), .cancelRecording, "short tap")
    }

    static func chordCancelsAndIgnoresUntilRelease() {
        var machine = Machine()
        _ = machine.handle(.triggerDown(at: 10, commandHeld: false))
        expectEqual(machine.handle(.otherKeyDown), .cancelRecording, "Fn+Arrow")
        expectEqual(machine.handle(.otherKeyDown), .none)
        expectEqual(machine.handle(.triggerUp(at: 12)), .none)
        expectEqual(machine.handle(.triggerDown(at: 13, commandHeld: false)), .startRecording(.hold), "next hold works")
    }

    static func commandTriggerStartsToggle() {
        var machine = Machine()
        expectEqual(machine.handle(.triggerDown(at: 1, commandHeld: true)), .startRecording(.toggle))
        expectEqual(machine.handle(.triggerUp(at: 1.1)), .none, "release keeps recording")
        expectEqual(machine.state, .toggled)
        expectEqual(machine.handle(.triggerDown(at: 30, commandHeld: false)), .none, "stops on release, not press")
        expectEqual(machine.handle(.triggerUp(at: 30.1)), .stopAndProcess)
        expectEqual(machine.state, .idle)
    }

    static func commandWhileHoldingLatchesToggle() {
        var machine = Machine()
        _ = machine.handle(.triggerDown(at: 1, commandHeld: false))
        expectEqual(machine.handle(.commandDown), .switchToToggle)
        expectEqual(machine.handle(.triggerUp(at: 2)), .none, "letting go keeps recording")
        expectEqual(machine.state, .toggled)
    }

    static func typingDuringToggleIsIgnored() {
        var machine = Machine()
        _ = machine.handle(.triggerDown(at: 1, commandHeld: true))
        _ = machine.handle(.triggerUp(at: 1.1))
        expectEqual(machine.handle(.otherKeyDown), .none)
        expectEqual(machine.handle(.commandDown), .none)
        expect(machine.isRecording, "still recording")
    }

    static func escapeCancelsEveryRecordingKind() {
        var hold = Machine()
        _ = hold.handle(.triggerDown(at: 1, commandHeld: false))
        expectEqual(hold.handle(.escape), .cancelRecording)
        expectEqual(hold.handle(.triggerUp(at: 3)), .none, "release after Esc is ignored")
        expectEqual(hold.state, .idle)

        var toggle = Machine()
        _ = toggle.handle(.triggerDown(at: 1, commandHeld: true))
        _ = toggle.handle(.triggerUp(at: 1.1))
        expectEqual(toggle.handle(.escape), .cancelRecording)
        expectEqual(toggle.state, .idle)
    }

    static func escapeWhenIdlePassesThrough() {
        var machine = Machine()
        expectEqual(machine.handle(.escape), .none)
    }

    static func resetAndForceIdle() {
        var machine = Machine()
        _ = machine.handle(.triggerDown(at: 1, commandHeld: true))
        expectEqual(machine.handle(.reset), .cancelRecording)
        expectEqual(machine.handle(.reset), .none, "reset when idle")

        _ = machine.handle(.triggerDown(at: 5, commandHeld: true))
        machine.forceIdle()
        expect(!machine.isRecording, "forceIdle stops tracking silently")
    }

    static func triggerFlagBits() {
        let fnDown: UInt64 = 0x0080_0000 | 0x100
        expect(ShortcutTrigger.fn.isDown(rawFlags: fnDown), "Fn bit")
        expect(!ShortcutTrigger.rightOption.isDown(rawFlags: fnDown), "no right option")
        expect(ShortcutTrigger.rightOption.isDown(rawFlags: 0x0008_0000 | 0x40), "right option bit")
        expect(!ShortcutTrigger.rightOption.isDown(rawFlags: 0x0008_0000 | 0x20), "left option is not right option")

        expect(ShortcutTrigger.fn.isOtherCommandHeld(rawFlags: 0x08), "left cmd counts for Fn")
        expect(!ShortcutTrigger.rightCommand.isOtherCommandHeld(rawFlags: 0x10), "right cmd trigger itself doesn't count")
        expect(ShortcutTrigger.rightCommand.isOtherCommandHeld(rawFlags: 0x10 | 0x08), "left cmd counts for right cmd")
    }
}
