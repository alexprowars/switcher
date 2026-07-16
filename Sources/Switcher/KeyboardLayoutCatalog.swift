import Carbon
import Foundation

struct KeyboardLayoutDescriptor: Identifiable, Hashable {
    let id: String
    let name: String
}

final class KeyboardLayoutCatalog {
    static let builtInEnglishID = "builtin.keyboardlayout.english-us"
    static let builtInRussianID = "builtin.keyboardlayout.russian-pc"

    let englishLayouts: [KeyboardLayoutDescriptor]
    let russianLayouts: [KeyboardLayoutDescriptor]

    init() {
        let descriptors = Self.installedKeyboardLayouts()
        let english = Self.uniqueSorted(
            descriptors.filter { Self.isLanguage($0.primaryLanguage, code: "en") }
        )
        let russian = Self.uniqueSorted(
            descriptors.filter { Self.isLanguage($0.primaryLanguage, code: "ru") }
        )

        if english.isEmpty || russian.isEmpty {
            englishLayouts = [
                KeyboardLayoutDescriptor(id: Self.builtInEnglishID, name: "English — US")
            ]
            russianLayouts = [
                KeyboardLayoutDescriptor(id: Self.builtInRussianID, name: "Русская — PC")
            ]
        } else {
            englishLayouts = english.map { KeyboardLayoutDescriptor(id: $0.id, name: $0.name) }
            russianLayouts = russian.map { KeyboardLayoutDescriptor(id: $0.id, name: $0.name) }
        }
    }

    func makeConverter(englishID: String, russianID: String) throws -> LayoutConverter {
        if
            englishID == Self.builtInEnglishID,
            russianID == Self.builtInRussianID
        {
            return .russianPCAndUS
        }

        guard
            let englishSource = Self.inputSource(withID: englishID),
            let russianSource = Self.inputSource(withID: russianID),
            let englishTranslator = KeyboardLayoutTranslator(inputSource: englishSource),
            let russianTranslator = KeyboardLayoutTranslator(inputSource: russianSource)
        else {
            throw KeyboardLayoutCatalogError.sourceUnavailable
        }

        var englishToRussian: [Character: Character] = [:]
        var russianToEnglish: [Character: Character] = [:]

        for keyCode in Self.characterKeyCodes {
            for shifted in [false, true] {
                guard
                    let englishCharacter = englishTranslator.character(
                        for: keyCode,
                        shifted: shifted
                    ),
                    let russianCharacter = russianTranslator.character(
                        for: keyCode,
                        shifted: shifted
                    ),
                    englishCharacter != russianCharacter
                else {
                    continue
                }

                englishToRussian[englishCharacter] = russianCharacter
                russianToEnglish[russianCharacter] = englishCharacter
            }
        }

        guard englishToRussian.count >= 20, russianToEnglish.count >= 20 else {
            throw KeyboardLayoutCatalogError.cannotBuildMapping
        }

        return LayoutConverter(
            englishToRussian: englishToRussian,
            russianToEnglish: russianToEnglish
        )
    }

    func selectLayout(withID id: String) throws {
        guard let source = Self.inputSource(withID: id) else {
            throw KeyboardLayoutCatalogError.sourceUnavailable
        }

        if !Self.booleanProperty(source, key: kTISPropertyInputSourceIsEnabled) {
            guard TISEnableInputSource(source) == noErr else {
                throw KeyboardLayoutCatalogError.cannotEnableSource
            }
        }

        guard TISSelectInputSource(source) == noErr else {
            throw KeyboardLayoutCatalogError.cannotSelectSource
        }
    }

    private struct InstalledLayout {
        let id: String
        let name: String
        let primaryLanguage: String
    }

    private static func installedKeyboardLayouts() -> [InstalledLayout] {
        let properties = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
            kTISPropertyInputSourceType as String: kTISTypeKeyboardLayout as String
        ] as CFDictionary

        guard let sources = TISCreateInputSourceList(properties, true)?.takeRetainedValue() else {
            return []
        }

        return (sources as NSArray).compactMap { value in
            let source = value as! TISInputSource
            guard TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) != nil else {
                return nil
            }
            guard
                let id = stringProperty(source, key: kTISPropertyInputSourceID),
                let name = stringProperty(source, key: kTISPropertyLocalizedName)
            else {
                return nil
            }

            return InstalledLayout(
                id: id,
                name: name,
                primaryLanguage: primaryLanguageProperty(source)
            )
        }
    }

    private static func inputSource(withID id: String) -> TISInputSource? {
        let properties = [kTISPropertyInputSourceID as String: id] as CFDictionary
        guard let sources = TISCreateInputSourceList(properties, true)?.takeRetainedValue() else {
            return nil
        }
        guard let source = (sources as NSArray).firstObject else { return nil }
        return (source as! TISInputSource)
    }

    private static func stringProperty(_ source: TISInputSource, key: CFString) -> String? {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }

    private static func booleanProperty(_ source: TISInputSource, key: CFString) -> Bool {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return false }
        let value = Unmanaged<CFBoolean>.fromOpaque(pointer).takeUnretainedValue()
        return CFBooleanGetValue(value)
    }

    private static func primaryLanguageProperty(_ source: TISInputSource) -> String {
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) else {
            return ""
        }
        let languages = Unmanaged<CFArray>.fromOpaque(pointer).takeUnretainedValue()
        return (languages as NSArray).firstObject as? String ?? ""
    }

    private static func uniqueSorted(_ layouts: [InstalledLayout]) -> [InstalledLayout] {
        var seen = Set<String>()
        return layouts
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func isLanguage(_ identifier: String, code: String) -> Bool {
        let normalized = identifier.lowercased().replacingOccurrences(of: "_", with: "-")
        return normalized == code || normalized.hasPrefix("\(code)-")
    }

    // Основная секция ANSI/ISO-клавиатуры без служебных и цифровых клавиш.
    private static let characterKeyCodes: [UInt16] = [
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17,
        18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33,
        34, 35, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 49, 50
    ]
}

private final class KeyboardLayoutTranslator {
    private let layoutData: CFData

    init?(inputSource: TISInputSource) {
        guard
            let pointer = TISGetInputSourceProperty(
                inputSource,
                kTISPropertyUnicodeKeyLayoutData
            )
        else {
            return nil
        }
        layoutData = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue()
    }

    func character(for keyCode: UInt16, shifted: Bool) -> Character? {
        guard let bytes = CFDataGetBytePtr(layoutData) else { return nil }
        let keyboardLayout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)

        var deadKeyState: UInt32 = 0
        var output = [UniChar](repeating: 0, count: 8)
        var outputLength = 0
        let carbonModifiers = shifted ? UInt32(shiftKey) : 0
        let modifierState = (carbonModifiers >> 8) & 0xFF

        let status = output.withUnsafeMutableBufferPointer { buffer in
            UCKeyTranslate(
                keyboardLayout,
                keyCode,
                UInt16(kUCKeyActionDown),
                modifierState,
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &deadKeyState,
                buffer.count,
                &outputLength,
                buffer.baseAddress
            )
        }

        guard status == noErr, outputLength > 0 else { return nil }
        let string = String(utf16CodeUnits: output, count: outputLength)
        guard string.count == 1 else { return nil }
        return string.first
    }
}

enum KeyboardLayoutCatalogError: LocalizedError {
    case sourceUnavailable
    case cannotBuildMapping
    case cannotEnableSource
    case cannotSelectSource

    var errorDescription: String? {
        switch self {
        case .sourceUnavailable:
            "Выбранная раскладка больше не доступна в macOS."
        case .cannotBuildMapping:
            "Не удалось построить соответствие для выбранной пары раскладок."
        case .cannotEnableSource:
            "macOS не разрешила включить целевую раскладку."
        case .cannotSelectSource:
            "macOS не разрешила выбрать целевую раскладку."
        }
    }
}
