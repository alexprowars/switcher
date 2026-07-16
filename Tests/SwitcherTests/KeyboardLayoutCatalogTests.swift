import XCTest
@testable import Switcher

final class KeyboardLayoutCatalogTests: XCTestCase {
    func testBuildsConverterForAvailableLayoutPair() throws {
        let catalog = KeyboardLayoutCatalog()

        XCTAssertFalse(catalog.englishLayouts.isEmpty)
        XCTAssertFalse(catalog.russianLayouts.isEmpty)

        _ = try catalog.makeConverter(
            englishID: try XCTUnwrap(catalog.englishLayouts.first?.id),
            russianID: try XCTUnwrap(catalog.russianLayouts.first?.id)
        )
    }

    func testSelectedRussianLayoutChangesPhysicalKeyMapping() throws {
        let catalog = KeyboardLayoutCatalog()
        let englishID = "com.apple.keylayout.ABC"
        let russianPCID = "com.apple.keylayout.RussianWin"
        let russianPhoneticID = "com.apple.keylayout.Russian-Phonetic"

        guard catalog.englishLayouts.contains(where: { $0.id == englishID }) else {
            throw XCTSkip("Системная раскладка ABC недоступна")
        }
        guard
            catalog.russianLayouts.contains(where: { $0.id == russianPCID }),
            catalog.russianLayouts.contains(where: { $0.id == russianPhoneticID })
        else {
            throw XCTSkip("Системные русские раскладки недоступны")
        }

        let pcConverter = try catalog.makeConverter(
            englishID: englishID,
            russianID: russianPCID
        )
        let phoneticConverter = try catalog.makeConverter(
            englishID: englishID,
            russianID: russianPhoneticID
        )

        XCTAssertEqual(pcConverter.convert("ghbdtn"), "привет")
        XCTAssertEqual(phoneticConverter.convert("privet"), "привет")
        XCTAssertNotEqual(phoneticConverter.convert("ghbdtn"), "привет")
    }
}
