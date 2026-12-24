import AppKit
import XCTest
@testable import Switcher

@MainActor
final class SelectedTextServiceTests: XCTestCase {
    func testCodexPastesOnceWithoutAXWriteAndRestoresClipboard() async throws {
        let editor = TestEditor()
        defer { editor.board.releaseGlobally() }
        editor.bundleIdentifier = "com.openai.codex"
        editor.directWrite = .ignored
        let direction = try await editor.convert()

        XCTAssertEqual(direction, .englishToRussian)
        XCTAssertEqual(editor.text, "привет")
        XCTAssertEqual(editor.writes, 0)
        XCTAssertEqual(editor.commands, [.paste])
        XCTAssertEqual(editor.board.string(forType: .string), "previous")
    }

    func testUnchangedSelectionAfterSuccessfulWriteFallsBackOnce() async throws {
        let editor = TestEditor()
        defer { editor.board.releaseGlobally() }
        editor.directWrite = .ignored
        editor.text = "руддщ"
        let direction = try await editor.convert()

        XCTAssertEqual(direction, .russianToEnglish)
        XCTAssertEqual(editor.text, "hello")
        XCTAssertEqual(editor.writes, 1)
        XCTAssertEqual(editor.commands, [.paste])
        XCTAssertEqual(editor.finishedSelections, 0)
    }

    func testAsynchronousWriteFinishesSelectionWithoutPasting() async throws {
        let editor = TestEditor()
        defer { editor.board.releaseGlobally() }
        let revision = editor.board.changeCount
        editor.directWrite = .delayed
        _ = try await editor.convert()

        XCTAssertEqual(editor.text, "привет")
        XCTAssertEqual(editor.finishedSelections, 1)
        XCTAssertTrue(editor.commands.isEmpty)
        XCTAssertEqual(editor.board.changeCount, revision)
    }

    func testMovedSelectionAndUncertainWritesDoNotTriggerPaste() async throws {
        for action in [TestEditor.Write.moved, .timeout] {
            let editor = TestEditor()
            defer { editor.board.releaseGlobally() }
            editor.directWrite = action
            do {
                _ = try await editor.convert()
                XCTFail("Expected a failed correction")
            } catch let error as SelectedTextError {
                XCTAssertEqual(error, action == .moved ? .focusChanged : .replacementFailed)
            }
            XCTAssertTrue(editor.commands.isEmpty)
            XCTAssertEqual(editor.finishedSelections, 0)
        }
    }

    func testReadingClipboardWithoutPastingDoesNotReportSuccess() async throws {
        let editor = TestEditor()
        defer { editor.board.releaseGlobally() }
        editor.bundleIdentifier = "com.openai.codex"
        editor.ignoresPaste = true
        do {
            _ = try await editor.convert()
            XCTFail("Expected a failed correction")
        } catch let error as SelectedTextError {
            XCTAssertEqual(error, .replacementFailed)
        }
        XCTAssertEqual(editor.commands, [.paste])
        XCTAssertEqual(editor.text, "ghbdtn")
        XCTAssertEqual(editor.board.string(forType: .string), "previous")
    }

    func testSelectionChangesWhilePreparingPaste() async throws {
        let editor = TestEditor()
        defer { editor.board.releaseGlobally() }
        editor.bundleIdentifier = "com.openai.codex"
        editor.changeWhilePreparingPaste = true
        do {
            _ = try await editor.convert()
            XCTFail("Expected the changed selection to cancel the paste")
        } catch let error as SelectedTextError {
            XCTAssertEqual(error, .focusChanged)
        }
        XCTAssertTrue(editor.commands.isEmpty)
        XCTAssertEqual(editor.text, "другое")
        XCTAssertEqual(editor.board.string(forType: .string), "previous")
    }
}

@MainActor
private final class TestEditor: SelectionTarget {
    enum Write { case ignored, delayed, moved, timeout }

    let board = NSPasteboard.withUniqueName()
    var bundleIdentifier: String? = "test.editor"
    var text = "ghbdtn"
    var range: CFRange? { CFRange(location: 0, length: text.utf16.count) }
    var selectedText: String? { selected ? text : "" }
    var directWrite: Write = .ignored
    var ignoresPaste = false
    var changeWhilePreparingPaste = false
    private var selected = true
    private var rangeMoved = false
    private(set) var writes = 0
    private(set) var commands: [EditingCommand] = []
    private(set) var finishedSelections = 0

    init() {
        board.clearContents()
        board.setString("previous", forType: .string)
    }

    func convert() async throws -> KeyboardLayoutDirection {
        try XCTSkipUnless(board.string(forType: .string) == "previous", "Pasteboard server unavailable")
        return try await SelectedTextService().convertSelectedText(in: self, using: .russianPCAndUS, pasteboard: board)
    }

    func checkFocus(checkRange: Bool) throws {
        if checkRange, rangeMoved { throw SelectedTextError.focusChanged }
        if changeWhilePreparingPaste, board.types?.contains(.init("org.nspasteboard.TransientType")) == true {
            text = "другое"
        }
    }

    func setSelectedText(_ replacement: String) throws -> Bool {
        writes += 1
        switch directWrite {
        case .ignored: break
        case .delayed: Task { @MainActor in text = replacement }
        case .moved: rangeMoved = true
        case .timeout: throw SelectedTextError.replacementFailed
        }
        return true
    }

    func sendCommand(_ command: EditingCommand) throws {
        commands.append(command)
        let replacement = try XCTUnwrap(board.string(forType: .string))
        if !ignoresPaste {
            text = replacement
            selected = false
        }
    }

    func finishSelection(replacement: String) {
        finishedSelections += 1
        selected = false
    }
}
