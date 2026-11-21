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

    func testTiesFollowFirstConvertibleLetter() {
        XCTAssertEqual(converter.replacement(for: "😀aя")?.direction, .englishToRussian)
        XCTAssertEqual(converter.replacement(for: "😀яa")?.direction, .russianToEnglish)
    }

    func testUnsupportedLettersAndEmojiDoNotOutvoteConvertibleText() {
        XCTAssertEqual(converter.convert("їїї a 👩🏽‍💻"), "їїї ф 👩🏽‍💻")
        XCTAssertNil(converter.replacement(for: "© ї 👩🏽‍💻"))
    }

    func testDecomposedRussianLetterIsOneKey() {
        XCTAssertEqual(converter.convert("е\u{308}ж"), "`;")
    }

    func testDirectionUsesLettersFromCustomLayout() {
        let converter = LayoutConverter(englishToRussian: ["é": "я"], russianToEnglish: ["я": "é"])
        XCTAssertEqual(converter.convert("café"), "cafя")
        XCTAssertNil(converter.replacement(for: "cafe"))
    }

    func testFullShiftedNumberRowRoundTrip() {
        let english = #"A ~!@#$%^&*()_+"#
        let russian = #"Ф Ё!"№;%:?*()_+"#
        XCTAssertEqual(converter.convert(english), russian)
        XCTAssertEqual(converter.convert(russian), english)
    }
}
