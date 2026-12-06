import Testing
import Foundation
import AppKit
@testable import KanbanCode

/// Deciding whether to accept a drag runs on the main thread every time the
/// pointer moves, so it must look only at types and file names: never decode
/// or convert the image.
@MainActor
@Suite struct ImageDropAcceptTests {
    private func pasteboard(fileURLs: [URL]) -> NSPasteboard {
        let board = NSPasteboard(name: .init("ImageDropAcceptTests-\(UUID().uuidString)"))
        board.clearContents()
        board.writeObjects(fileURLs as [NSURL])
        return board
    }

    private func tempFile(_ name: String, contents: Data) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ImageDropAcceptTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try contents.write(to: url)
        return url
    }

    @Test func acceptsImageFileWithoutDecodingIt() throws {
        // Not a real PNG: accepting it proves the check never decoded it.
        let url = try tempFile("shot.png", contents: Data("not really a png".utf8))
        let board = pasteboard(fileURLs: [url])
        defer { board.releaseGlobally() }
        #expect(ImageDropNSView.accepts(board, takesFiles: false))
    }

    @Test func acceptsPNGDataOnThePasteboard() {
        let board = NSPasteboard(name: .init("ImageDropAcceptTests-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png)
        #expect(ImageDropNSView.accepts(board, takesFiles: false))
    }

    @Test func otherFilesOnlyWhenTheViewTakesFiles() throws {
        let url = try tempFile("notes.txt", contents: Data("hello".utf8))
        let board = pasteboard(fileURLs: [url])
        defer { board.releaseGlobally() }
        #expect(!ImageDropNSView.accepts(board, takesFiles: false))
        #expect(ImageDropNSView.accepts(board, takesFiles: true))
    }

    @Test func rejectsAnEmptyPasteboard() {
        let board = NSPasteboard(name: .init("ImageDropAcceptTests-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        board.clearContents()
        #expect(!ImageDropNSView.accepts(board, takesFiles: true))
    }
}
