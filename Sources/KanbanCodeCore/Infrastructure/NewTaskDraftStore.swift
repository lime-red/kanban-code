import Foundation

/// The unsent text of the New Task dialog, kept on disk while it is typed
/// so a crash, a failed start or a stray Escape doesn't lose it (#45).
/// The dialog deletes it once the card is created: from then on the card
/// holds the prompt (`Link.promptBody`), and `PromptDeliveryCheck` makes
/// sure the assistant really got it.
public struct NewTaskDraft: Codable, Equatable, Sendable {
    public var title: String
    public var prompt: String
    public var savedAt: Date

    public init(title: String, prompt: String, savedAt: Date = Date()) {
        self.title = title
        self.prompt = prompt
        self.savedAt = savedAt
    }

    /// Nothing worth keeping: no prompt (a title alone is quick to retype).
    public var isEmpty: Bool {
        prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct NewTaskDraftStore: Sendable {
    public let path: String

    public init(baseDir: String? = nil) {
        let root = baseDir ?? (NSHomeDirectory() as NSString).appendingPathComponent(".kanban-code")
        path = (root as NSString).appendingPathComponent("new-task-draft.json")
    }

    public func load() -> NewTaskDraft? {
        guard let data = FileManager.default.contents(atPath: path),
              let draft = try? Self.decoder.decode(NewTaskDraft.self, from: data),
              !draft.isEmpty else { return nil }
        return draft
    }

    /// Saves `draft`, or deletes the file when it is empty.
    public func save(_ draft: NewTaskDraft) {
        guard !draft.isEmpty else { return clear() }
        do {
            try FileManager.default.createDirectory(
                atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try Self.encoder.encode(draft).write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
            KanbanCodeLog.warn("new-task", "Could not save the draft: \(error.localizedDescription)")
        }
    }

    public func clear() {
        try? FileManager.default.removeItem(atPath: path)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
