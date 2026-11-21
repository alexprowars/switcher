import AppKit
import Carbon
import XCTest
@testable import Switcher

final class HotKeyConfigurationTests: XCTestCase {
    func testReadsExistingPreferenceFormat() throws {
        let stored = Data(#"{"keyCode":37,"modifiers":2304}"#.utf8)
        let shortcut = try JSONDecoder().decode(HotKeyConfiguration.self, from: stored)
        XCTAssertTrue(shortcut.isValid)
        XCTAssertEqual(shortcut, .default)
    }

    func testRejectsUnmodifiedKeysAndInvalidStoredValues() {
        let command = UInt32(cmdKey)
        XCTAssertFalse(HotKeyConfiguration(keyCode: 37, modifiers: 0).isValid)
        XCTAssertFalse(HotKeyConfiguration(keyCode: 37, modifiers: UInt32.max).isValid)
        XCTAssertFalse(HotKeyConfiguration(keyCode: 55, modifiers: command).isValid)
        XCTAssertFalse(HotKeyConfiguration(keyCode: 999, modifiers: command).isValid)
    }

    func testRecordingUsesPhysicalKeyAndIgnoresCapsLock() throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.option, .command, .capsLock],
            timestamp: 0, windowNumber: 0, context: nil, characters: "Д", charactersIgnoringModifiers: "д",
            isARepeat: false, keyCode: UInt16(kVK_ANSI_L)
        ))
        XCTAssertEqual(HotKeyConfiguration.from(event: event), .default)
    }
}
