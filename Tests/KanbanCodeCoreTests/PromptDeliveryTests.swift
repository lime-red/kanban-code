import Testing
import Foundation
@testable import KanbanCodeCore

/// #45: a New Task prompt is never lost: kept as a draft while typed, and
/// queued again on the card when Claude's transcript doesn't show it.
@Suite("Prompt delivery")
struct PromptDeliveryTests {

    private func tempDir() throws -> String {
        let dir = NSTemporaryDirectory() + "kanban-code-delivery-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        return dir
    }

    private func transcript(in dir: String, firstPrompt: String) throws -> String {
        let path = (dir as NSString).appendingPathComponent("s1.jsonl")
        let content = try String(data: JSONEncoder().encode(firstPrompt), encoding: .utf8)!
        let lines = [
            #"{"type":"user","sessionId":"s1","message":{"content":"__CONTENT__"},"cwd":"/p"}"#
                .replacingOccurrences(of: "\"__CONTENT__\"", with: content),
            #"{"type":"assistant","sessionId":"s1","message":{"content":[{"type":"text","text":"ok"}]}}"#,
        ]
        try lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    // MARK: - Matching

    @Test("The same prompt counts as delivered, whatever the line wrapping")
    func sameText() {
        let sent = "Plan the Gitea upgrade.\n\nCheck the backups first,\n  then the runners."
        #expect(PromptDeliveryCheck.isDelivered(sent: sent, firstPrompt: "Plan the Gitea upgrade. Check the backups first, then the runners."))
    }

    @Test("A different or missing first prompt is not delivered")
    func different() {
        #expect(!PromptDeliveryCheck.isDelivered(sent: "Plan the Gitea upgrade", firstPrompt: "hello"))
        #expect(!PromptDeliveryCheck.isDelivered(sent: "Plan the Gitea upgrade", firstPrompt: nil))
    }

    @Test("Only the text before the first image is compared")
    func images() {
        let sent = "Why does this crash? [Image #1] and this [Image #2]"
        #expect(PromptDeliveryCheck.probe(for: sent) == "Why does this crash?")
        #expect(PromptDeliveryCheck.isDelivered(sent: sent, firstPrompt: "Why does this crash? ![image](/tmp/a.png) and this"))
        // Nothing but an image: nothing to compare, so it isn't held back.
        #expect(PromptDeliveryCheck.isDelivered(sent: "[Image #1]", firstPrompt: nil))
    }

    @Test("A long prompt is compared on its start")
    func longPrompt() {
        let sent = String(repeating: "word ", count: 2_000)
        #expect(PromptDeliveryCheck.probe(for: sent)?.count == PromptDeliveryCheck.probeLength)
        #expect(PromptDeliveryCheck.isDelivered(sent: sent, firstPrompt: sent))
    }

    // MARK: - Waiting on the transcript

    @Test("Waiting ends as soon as the transcript shows the prompt")
    func waitFindsIt() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = try transcript(in: dir, firstPrompt: "Plan the Gitea upgrade")
        let delivered = await PromptDeliveryCheck.waitForDelivery(
            sent: "Plan the Gitea upgrade", transcriptPath: { path },
            timeout: .seconds(5), interval: .milliseconds(50))
        #expect(delivered)
    }

    @Test("A transcript that appears later, or never, is waited for until the timeout")
    func waitTimesOut() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = try transcript(in: dir, firstPrompt: "something else the person typed")
        let wrong = await PromptDeliveryCheck.waitForDelivery(
            sent: "Plan the Gitea upgrade", transcriptPath: { path },
            timeout: .milliseconds(200), interval: .milliseconds(50))
        #expect(!wrong)
        let none = await PromptDeliveryCheck.waitForDelivery(
            sent: "Plan the Gitea upgrade", transcriptPath: { nil },
            timeout: .milliseconds(200), interval: .milliseconds(50))
        #expect(!none)
    }

    // MARK: - Draft

    @Test("A draft survives on disk until it is cleared")
    func draftRoundTrip() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let store = NewTaskDraftStore(baseDir: dir)
        #expect(store.load() == nil)
        let saved = Date(timeIntervalSince1970: 1_800_000_000)
        store.save(NewTaskDraft(title: "Gitea", prompt: "Plan the upgrade", savedAt: saved))
        #expect(store.load() == NewTaskDraft(title: "Gitea", prompt: "Plan the upgrade", savedAt: saved))
        store.clear()
        #expect(store.load() == nil)
    }

    @Test("An empty prompt deletes the draft instead of saving it")
    func emptyDraft() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let store = NewTaskDraftStore(baseDir: dir)
        store.save(NewTaskDraft(title: "t", prompt: "kept"))
        store.save(NewTaskDraft(title: "just a title", prompt: "  \n"))
        #expect(store.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: store.path))
    }
}
