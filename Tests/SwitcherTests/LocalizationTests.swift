import XCTest
@testable import Switcher

@MainActor
final class LocalizationTests: XCTestCase {
    func testSystemUsesFirstSupportedPreferredLanguageAndFallsBackToEnglish() {
        for (preferences, expected) in [
            (["fi-FI", "ru-RU", "en-US"], "ru"),
            (["en-GB", "ru-RU"], "en"),
            (["ru-KZ"], "ru"),
            (["de-DE", "fi-FI"], "en"),
            ([], "en")
        ] {
            let strings = InterfaceStrings(language: .system, preferredLanguages: preferences)
            XCTAssertEqual(strings.languageCode, expected, "Preferences: \(preferences)")
        }
    }

    func testExplicitChoiceOverridesSystemForLabelsAndFormattedMessages() {
        let ru = InterfaceStrings(language: .ru, preferredLanguages: ["en-US"])
        let en = InterfaceStrings(language: .en, preferredLanguages: ["ru-RU"])

        XCTAssertEqual(ru.text("Settings…"), "Настройки…")
        XCTAssertEqual(en.text("Settings…"), "Settings…")
        XCTAssertEqual(ru.format("Correct Selection  %@", "⌥⌘L"), "Исправить выделение  ⌥⌘L")
        XCTAssertEqual(en.format("Correct Selection  %@", "⌥⌘L"), "Correct Selection  ⌥⌘L")

        let shortcut = HotKeyConfiguration(keyCode: 49, modifiers: 2304)
        XCTAssertEqual(shortcut.displayName(using: ru), "⌥⌘Пробел")
        XCTAssertEqual(shortcut.displayName(using: en), "⌥⌘Space")
        let error = HotKeyRegistrationError(status: -9876)
        XCTAssertEqual(error.message(using: ru), "Не удалось зарегистрировать сочетание клавиш (код ошибки -9876).")
        XCTAssertEqual(error.message(using: en), "macOS could not register the keyboard shortcut (error -9876).")
    }

    func testAppStartsInSystemModeAndPersistsLanguageAcrossLaunches() throws {
        let suite = "SwitcherTests.Localization." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(defaults: defaults)
        XCTAssertEqual(model.interfaceLanguage, .system)

        model.setInterfaceLanguage(.ru)
        XCTAssertEqual(model.strings.text("Settings…"), "Настройки…")
        XCTAssertEqual(defaults.string(forKey: "interfaceLanguage"), "ru")
        let reopened = AppModel(defaults: defaults)
        XCTAssertEqual(reopened.interfaceLanguage, .ru)
        XCTAssertEqual(reopened.strings.text("Settings…"), "Настройки…")

        reopened.setInterfaceLanguage(.en)
        XCTAssertEqual(reopened.strings.text("Settings…"), "Settings…")
        reopened.setInterfaceLanguage(.system)
        XCTAssertEqual(AppModel(defaults: defaults).interfaceLanguage, .system)

        defaults.set("obsolete-option", forKey: "interfaceLanguage")
        XCTAssertEqual(AppModel(defaults: defaults).interfaceLanguage, .system)
    }

    func testPackagedTranslationsHaveTheSameKeysAndFormatArguments() throws {
        func table(_ language: String) throws -> [String: String] {
            let bundleURL = try XCTUnwrap(InterfaceStrings.resourceBundle.resourceURL)
            let url = bundleURL.appendingPathComponent("\(language).lproj/Localizable.strings")
            let data = try Data(contentsOf: url)
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
            return try XCTUnwrap(plist as? [String: String])
        }

        let en = try table("en")
        let ru = try table("ru")
        XCTAssertFalse(en.isEmpty)
        XCTAssertEqual(Set(en.keys), Set(ru.keys))
        let english = InterfaceStrings(language: .en, preferredLanguages: [])
        let russian = InterfaceStrings(language: .ru, preferredLanguages: [])
        for (key, value) in en {
            let translation = try XCTUnwrap(ru[key])
            XCTAssertFalse(translation.isEmpty, key)
            XCTAssertEqual(english.text(key), value, key)
            XCTAssertEqual(russian.text(key), translation, key)
            let specifiers = /%(?:\d+\$)?(?:ll|l|z)?[@diufsgxX]/
            XCTAssertEqual(value.matches(of: specifiers).map { String($0.output) }.sorted(),
                           translation.matches(of: specifiers).map { String($0.output) }.sorted(), key)
        }
    }
}
