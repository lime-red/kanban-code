import Foundation

/// The "Mac-style terminal" switch in Settings > General. On unless turned
/// off. With it on, a card's terminal behaves like Claude Code run in a Mac
/// terminal app:
/// - Claude Code gets the mouse, so its own selection copies as you select,
///   with wrapped lines joined (the terminal view side, `TerminalCache`);
/// - ⌘← and ⌘→ go to the start and end of the line (`MacTerminalKeys`);
/// - the tmux server passes focus changes and clipboard copies through
///   (`tmuxCommands`).
public enum MacTerminalBehaviour {
    public static let enabledKey = "macTerminalBehaviour"

    public static func enabledInSettings() -> Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// tmux commands that set the server options for `enabled`. They are
    /// server-wide, so they override the same options from `~/.tmux.conf`.
    /// Turning the switch off puts tmux's defaults back, then re-reads
    /// `~/.tmux.conf` (quietly, when there is one) so its own values win
    /// again.
    public static func tmuxCommands(enabled: Bool) -> [[String]] {
        if enabled {
            return [
                // Claude Code keeps track of focus to know when to notify.
                ["set-option", "-s", "focus-events", "on"],
                // OSC 52 from the program reaches the terminal view, which
                // writes it to the Mac clipboard. Needed for sessions on a
                // machine, where the program can't run pbcopy on this Mac.
                ["set-option", "-s", "set-clipboard", "on"],
            ]
        }
        return [
            ["set-option", "-s", "-u", "focus-events"],
            ["set-option", "-s", "-u", "set-clipboard"],
            // tmux doesn't expand `~` itself. run-shell runs on the server's
            // host (a machine's own home for a remote card), and the `tmux`
            // in it reaches this server through $TMUX.
            ["run-shell", "[ -f ~/.tmux.conf ] && tmux source-file ~/.tmux.conf; true"],
        ]
    }
}

/// The bytes ⌘← and ⌘→ send with the Mac-style terminal on: Ctrl-A and
/// Ctrl-E, as iTerm's "natural text editing" does. SwiftTerm on its own
/// sends the word-movement codes for them (`moveToLeftEndOfLine:` →
/// ESC b), which is why ⌘← moved one word.
public enum MacTerminalKeys {
    public static let leftArrowKeyCode: UInt16 = 123
    public static let rightArrowKeyCode: UInt16 = 124

    /// `onlyCommand` is whether ⌘ is the only modifier held (arrow keys
    /// always carry the function and numeric-pad flags; those don't count).
    public static func bytes(keyCode: UInt16, onlyCommand: Bool) -> [UInt8]? {
        guard onlyCommand else { return nil }
        switch keyCode {
        case leftArrowKeyCode: return [0x01]
        case rightArrowKeyCode: return [0x05]
        default: return nil
        }
    }
}
