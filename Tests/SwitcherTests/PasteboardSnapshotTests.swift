import AppKit
import XCTest
@testable import Switcher

final class PasteboardSnapshotTests: XCTestCase {
    func testRestoresEveryItemAndRepresentation() throws {
        try withPasteboard { board in
            let custom = NSPasteboard.PasteboardType("org.switcher.test.data")
            let first = NSPasteboardItem()
            first.setString("первый", forType: .string)
            first.setData(Data([0, 42, 255]), forType: custom)
            let second = NSPasteboardItem()
            second.setString("второй", forType: .string)
            XCTAssertTrue(board.writeObjects([first, second]))

            let snapshot = try PasteboardSnapshot(board)
            board.clearContents()
            board.setString("temporary", forType: .string)
            snapshot.restore(to: board, ifUnchangedSince: board.changeCount)

            let items = try XCTUnwrap(board.pasteboardItems)
            XCTAssertEqual(items.compactMap { $0.string(forType: .string) }, ["первый", "второй"])
            XCTAssertEqual(items.first?.data(forType: custom), Data([0, 42, 255]))
        }
    }

    func testRestoresEmptyBoardAndPreservesLaterCopies() throws {
        try withPasteboard { board in
            let snapshot = try PasteboardSnapshot(board)
            board.setString("temporary", forType: .string)
            snapshot.restore(to: board, ifUnchangedSince: board.changeCount)
            XCTAssertNil(board.string(forType: .string))

            let previous = board.changeCount
            board.clearContents()
            board.setString("другая копия", forType: .string)
            snapshot.restore(to: board, ifUnchangedSince: previous)
            XCTAssertEqual(board.string(forType: .string), "другая копия")
        }
    }

    private func withPasteboard(_ body: (NSPasteboard) throws -> Void) throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        try XCTSkipUnless(board.setString("probe", forType: .string), "The macOS pasteboard server is unavailable.")
        board.clearContents()
        try body(board)
    }
}
