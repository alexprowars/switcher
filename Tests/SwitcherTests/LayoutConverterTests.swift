import XCTest
@testable import Switcher

final class LayoutConverterTests: XCTestCase {
    private let converter = LayoutConverter.russianPCAndUS

    func testConvertsEnglishKeysToRussianLetters() {
        XCTAssertEqual(converter.convert("ghbdtn"), "привет")
        XCTAssertEqual(converter.convert("руддщ"), "hello")
    }

    func testPreservesCaseAndMapsPunctuationByPhysicalKey() {
        XCTAssertEqual(converter.convert("Ghbdtn? Vbh!"), "Привет, Мир!")
        XCTAssertEqual(converter.convert("Привет, Мир!"), "Ghbdtn? Vbh!")
    }

    func testConvertsYoAndRussianPCNumberRowSymbols() {
        XCTAssertEqual(converter.convert("~krf #1"), "Ёлка №1")
        XCTAssertEqual(converter.convert("Ёлка №1"), "~krf #1")
    }

    func testPreservesWhitespaceAndUnsupportedCharacters() {
        XCTAssertEqual(converter.convert("ghbdtn\n🌍"), "привет\n🌍")
    }

    func testLeavesTextWithoutLettersUnchanged() {
        XCTAssertEqual(converter.convert("123 !?"), "123 !?")
    }

    func testUsesMappingsFromSelectedLayouts() {
        let selectedLayoutsConverter = LayoutConverter(
            englishToRussian: ["a": "я", "b": "ю"],
            russianToEnglish: ["я": "a", "ю": "b"]
        )

        XCTAssertEqual(selectedLayoutsConverter.convert("ab"), "яю")
        XCTAssertEqual(selectedLayoutsConverter.convert("яю"), "ab")
    }

    func testUsesDominantScriptForMixedText() {
        XCTAssertEqual(
            LayoutConverter.detectedDirection(in: "test я"),
            .englishToRussian
        )
        XCTAssertEqual(
            LayoutConverter.detectedDirection(in: "тест a"),
            .russianToEnglish
        )
    }
}
