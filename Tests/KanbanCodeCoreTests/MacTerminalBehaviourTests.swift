import Testing
import Foundation
@testable import KanbanCodeCore

/// Settings > General > Mac-style terminal (#23).
@Suite("Mac-style terminal")
struct MacTerminalBehaviourTests {

    @Test("On sets focus-events and set-clipboard server-wide")
    func onCommands() {
        #expect(MacTerminalBehaviour.tmuxCommands(enabled: true) == [
            ["set-option", "-s", "focus-events", "on"],
            ["set-option", "-s", "set-clipboard", "on"],
        ])
    }

    @Test("Off puts tmux's defaults back, then lets ~/.tmux.conf win again")
    func offCommands() {
        let commands = MacTerminalBehaviour.tmuxCommands(enabled: false)
        #expect(commands.prefix(2) == [
            ["set-option", "-s", "-u", "focus-events"],
            ["set-option", "-s", "-u", "set-clipboard"],
        ])
        // tmux doesn't expand ~ in source-file, so it goes through a shell
        // on the server's host.
        #expect(commands.last?.first == "run-shell")
        #expect(commands.last?.last?.contains("tmux source-file ~/.tmux.conf") == true)
    }

    @Test("The switch is on unless turned off")
    func defaultsOn() {
        let key = MacTerminalBehaviour.enabledKey
        let saved = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
        #expect(MacTerminalBehaviour.enabledInSettings())
        UserDefaults.standard.set(false, forKey: key)
        #expect(!MacTerminalBehaviour.enabledInSettings())
    }

    @Test("⌘← and ⌘→ send Ctrl-A and Ctrl-E")
    func commandArrows() {
        #expect(MacTerminalKeys.bytes(keyCode: MacTerminalKeys.leftArrowKeyCode, onlyCommand: true) == [0x01])
        #expect(MacTerminalKeys.bytes(keyCode: MacTerminalKeys.rightArrowKeyCode, onlyCommand: true) == [0x05])
    }

    @Test("Other modifiers and other keys are left alone")
    func othersUntouched() {
        // ⌥← stays word movement, ⇧⌘← stays the terminal's own.
        #expect(MacTerminalKeys.bytes(keyCode: MacTerminalKeys.leftArrowKeyCode, onlyCommand: false) == nil)
        #expect(MacTerminalKeys.bytes(keyCode: 0, onlyCommand: true) == nil)   // ⌘A
        #expect(MacTerminalKeys.bytes(keyCode: 126, onlyCommand: true) == nil) // ⌘↑
    }
}
