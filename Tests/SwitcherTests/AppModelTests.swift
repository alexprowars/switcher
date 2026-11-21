import XCTest
@testable import Switcher

@MainActor
final class AppModelTests: XCTestCase {
    func testRestoresLegacyDefaultsAndPreviewsTheSavedLayoutPair() throws {
        let defaults = MemoryDefaults()
        let catalog = KeyboardLayoutCatalog()
        let english = try XCTUnwrap(
            catalog.englishLayouts.first { $0.id == "com.apple.keylayout.US" } ?? catalog.englishLayouts.first
        )
        let russian = try XCTUnwrap(
            catalog.russianLayouts.first { $0.id == "com.apple.keylayout.Russian-Phonetic" } ?? catalog.russianLayouts.first
        )
        defaults.set(Data(#"{"keyCode":18,"modifiers":2304}"#.utf8), forKey: "selectedTextHotKey")
        defaults.set(english.id, forKey: "englishKeyboardLayoutID")
        defaults.set(russian.id, forKey: "russianKeyboardLayoutID")
        defaults.set(true, forKey: "switchLayoutAfterConversion")

        let model = AppModel(defaults: defaults)
        let converter = try catalog.makeConverter(englishID: english.id, russianID: russian.id)
        let sample = "Ghbdtn! 🌍"
        XCTAssertEqual(model.hotKey, HotKeyConfiguration(keyCode: 18, modifiers: 2304))
        XCTAssertEqual(model.selectedEnglishLayoutID, english.id)
        XCTAssertEqual(model.selectedRussianLayoutID, russian.id)
        XCTAssertTrue(model.switchLayoutAfterConversion)
        XCTAssertNotEqual(converter.convert(sample), sample)
        XCTAssertEqual(model.previewConversion(sample), converter.convert(sample))
        XCTAssertNil(model.layoutErrorMessage)
    }

    func testRemovedLayoutsAndDamagedShortcutUseFreshInstallDefaults() {
        let fresh = AppModel(defaults: MemoryDefaults())
        let defaults = MemoryDefaults()
        defaults.set(Data("corrupt".utf8), forKey: "selectedTextHotKey")
        defaults.set("removed.english", forKey: "englishKeyboardLayoutID")
        defaults.set("removed.russian", forKey: "russianKeyboardLayoutID")

        let model = AppModel(defaults: defaults)
        XCTAssertEqual(model.hotKey, .default)
        XCTAssertEqual(model.selectedEnglishLayoutID, fresh.selectedEnglishLayoutID)
        XCTAssertEqual(model.selectedRussianLayoutID, fresh.selectedRussianLayoutID)
        XCTAssertEqual(model.previewConversion("ghbdtn"), fresh.previewConversion("ghbdtn"))
        XCTAssertNil(model.layoutErrorMessage)

        defaults.set(Data(#"{"keyCode":18,"modifiers":0}"#.utf8), forKey: "selectedTextHotKey")
        XCTAssertEqual(AppModel(defaults: defaults).hotKey, .default)
    }

    func testRejectingUnavailableLayoutPreservesLastWorkingPairAndPreferences() {
        let defaults = MemoryDefaults()
        let model = AppModel(defaults: defaults)
        let english = model.selectedEnglishLayoutID
        let russian = model.selectedRussianLayoutID
        model.setEnglishLayout(english)
        model.setRussianLayout(russian)
        model.setSwitchLayoutAfterConversion(true)
        let expected = model.previewConversion("руддщ")
        XCTAssertNotEqual(expected, "руддщ")

        model.setRussianLayout("removed.russian")
        XCTAssertNotNil(model.layoutErrorMessage)
        XCTAssertEqual(model.selectedRussianLayoutID, russian)
        XCTAssertEqual(model.selectedEnglishLayoutID, english)
        XCTAssertEqual(model.previewConversion("руддщ"), expected)
        XCTAssertEqual(defaults.string(forKey: "englishKeyboardLayoutID"), english)
        XCTAssertEqual(defaults.string(forKey: "russianKeyboardLayoutID"), russian)
        XCTAssertTrue(defaults.bool(forKey: "switchLayoutAfterConversion"))

        let reopened = AppModel(defaults: defaults)
        XCTAssertNil(reopened.layoutErrorMessage)
        XCTAssertTrue(reopened.switchLayoutAfterConversion)
        reopened.setSwitchLayoutAfterConversion(false)
        XCTAssertFalse(defaults.bool(forKey: "switchLayoutAfterConversion"))
    }
}

private final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    override func set(_ value: Any?, forKey key: String) {
        values[key] = value
    }

    override func set(_ value: Bool, forKey key: String) {
        values[key] = value
    }

    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
}
