import Testing
@testable import KanbanCodeCore

/// #46: a terminal that opens before its machine has connected (the drawer,
/// right after a restart) learns from the card that the session is remote.
@Suite("Recorded machine of a terminal")
struct RecordedMachineTests {
    private func card(remote: RemoteLink?, isRemote: Bool) -> Link {
        var link = Link(tmuxLink: TmuxLink(sessionName: "claude-b5f232dd", extraSessions: ["claude-b5f232dd-sh1"]))
        link.remote = remote
        link.isRemote = isRemote
        return link
    }

    @Test("A card running on a machine names it for each of its terminals")
    func remoteCard() {
        let link = card(remote: RemoteLink(machineName: "netbox-hl"), isRemote: true)
        #expect(link.recordedMachine(forSession: "claude-b5f232dd") == "netbox-hl")
        #expect(link.recordedMachine(forSession: "claude-b5f232dd-sh1") == "netbox-hl")
        #expect(link.recordedMachine(forSession: "claude-other") == nil)
    }

    @Test("A local card, or one whose files only sync to a machine, names none")
    func localCards() {
        #expect(card(remote: nil, isRemote: false).recordedMachine(forSession: "claude-b5f232dd") == nil)
        #expect(card(remote: RemoteLink(machineName: "netbox-hl"), isRemote: false)
            .recordedMachine(forSession: "claude-b5f232dd") == nil)
        #expect(card(remote: RemoteLink(mode: .mutagen, machineName: "netbox-hl"), isRemote: true)
            .recordedMachine(forSession: "claude-b5f232dd") == nil)
    }
}
