import XCTest
@testable import Switcher

@MainActor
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

    func testBuiltInFallbackCanBePairedWithEitherSystemLayout() throws {
        let catalog = KeyboardLayoutCatalog()
        let englishID = "com.apple.keylayout.ABC"
        let russianID = "com.apple.keylayout.RussianWin"
        guard catalog.englishLayouts.contains(where: { $0.id == englishID }),
              catalog.russianLayouts.contains(where: { $0.id == russianID }) else {
            throw XCTSkip("Системная пара ABC и Русская — ПК недоступна")
        }
        let builtInEnglish = try catalog.makeConverter(
            englishID: KeyboardLayoutCatalog.builtInEnglishID, russianID: russianID
        )
        let builtInRussian = try catalog.makeConverter(
            englishID: englishID, russianID: KeyboardLayoutCatalog.builtInRussianID
        )
        XCTAssertEqual(builtInEnglish.convert("Ghbdtn?"), "Привет,")
        XCTAssertEqual(builtInRussian.convert("Привет,"), "Ghbdtn?")
    }

    func testMissingLayoutIDFailsInsteadOfUsingAnotherMapping() {
        let catalog = KeyboardLayoutCatalog()
        XCTAssertThrowsError(try catalog.makeConverter(
            englishID: "missing", russianID: KeyboardLayoutCatalog.builtInRussianID
        ))
    }
}
