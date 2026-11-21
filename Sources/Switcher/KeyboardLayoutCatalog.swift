import Carbon
import Foundation

struct KeyboardLayoutDescriptor: Identifiable, Hashable, Sendable {
    let id: String
    let name: String

    @MainActor
    func displayName(using strings: InterfaceStrings) -> String {
        switch id {
        case KeyboardLayoutCatalog.builtInEnglishID, KeyboardLayoutCatalog.builtInRussianID:
            strings.text(name)
        default:
            name
        }
    }
}

@MainActor
struct KeyboardLayoutCatalog {
    static let builtInEnglishID = "builtin.keyboardlayout.english-us"
    static let builtInRussianID = "builtin.keyboardlayout.russian-pc"

    let englishLayouts: [KeyboardLayoutDescriptor]
    let russianLayouts: [KeyboardLayoutDescriptor]

    init() {
        let sources = Self.sources(matching: [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource,
            kTISPropertyInputSourceType: kTISTypeKeyboardLayout
        ])
        var byLanguage: [String: [String: KeyboardLayoutDescriptor]] = [:]
        for source in sources {
            guard
                let languages: CFArray = Self.property(kTISPropertyInputSourceLanguages, of: source),
                let primaryLanguage = (languages as? [String])?.first,
                let language = Locale.Language(identifier: primaryLanguage).languageCode?.identifier,
                language == "en" || language == "ru",
                TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) != nil,
                let id: CFString = Self.property(kTISPropertyInputSourceID, of: source),
                let name: CFString = Self.property(kTISPropertyLocalizedName, of: source)
            else { continue }
            byLanguage[language, default: [:]][id as String] = .init(id: id as String, name: name as String)
        }

        func choices(for language: String, fallback: KeyboardLayoutDescriptor) -> [KeyboardLayoutDescriptor] {
            guard let layouts = byLanguage[language] else { return [fallback] }
            return layouts.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        englishLayouts = choices(for: "en", fallback: .init(id: Self.builtInEnglishID, name: "English — US"))
        russianLayouts = choices(for: "ru", fallback: .init(id: Self.builtInRussianID, name: "Russian — PC"))
    }

    func makeConverter(englishID: String, russianID: String) throws -> LayoutConverter {
        let english = try englishID == Self.builtInEnglishID ? .us : Self.physicalLayout(id: englishID)
        let russian = try russianID == Self.builtInRussianID ? .russianPC : Self.physicalLayout(id: russianID)
        let converter = LayoutConverter(english: english, russian: russian)
        guard converter.supportsBothDirections else { throw KeyboardLayoutCatalogError.cannotBuildMapping }
        return converter
    }

    func selectLayout(withID id: String) throws {
        // A fallback map can exist even when macOS has no corresponding input source.
        let candidates: [String] = switch id {
        case Self.builtInEnglishID: ["com.apple.keylayout.ABC", "com.apple.keylayout.US"]
        case Self.builtInRussianID: ["com.apple.keylayout.RussianWin"]
        default: [id]
        }
        guard let source = candidates.lazy.compactMap({ Self.source(id: $0) }).first else {
            throw KeyboardLayoutCatalogError.sourceUnavailable
        }
        let enabled: CFBoolean? = Self.property(kTISPropertyInputSourceIsEnabled, of: source)
        if enabled != kCFBooleanTrue {
            guard TISEnableInputSource(source) == noErr else { throw KeyboardLayoutCatalogError.cannotEnableSource }
        }
        guard TISSelectInputSource(source) == noErr else { throw KeyboardLayoutCatalogError.cannotSelectSource }
    }

    private static func physicalLayout(id: String) throws -> PhysicalKeyboardLayout {
        guard
            let source = source(id: id),
            let data: CFData = property(kTISPropertyUnicodeKeyLayoutData, of: source),
            let bytes = CFDataGetBytePtr(data)
        else { throw KeyboardLayoutCatalogError.sourceUnavailable }

        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        let keyboardType = UInt32(LMGetKbdType())
        return withExtendedLifetime(data) {
            PhysicalKeyboardLayout { keyCode, shifted in
                var state: UInt32 = 0
                var outputLength = 0
                var output = [UniChar](repeating: 0, count: 8)
                let capacity = output.count
                let status = UCKeyTranslate(
                    layout, keyCode, UInt16(kUCKeyActionDown), shifted ? UInt32(shiftKey) >> 8 : 0,
                    keyboardType, OptionBits(kUCKeyTranslateNoDeadKeysMask), &state, capacity, &outputLength, &output
                )
                guard status == noErr, outputLength > 0 else { return nil }
                let string = String(decoding: output.prefix(outputLength), as: UTF16.self)
                return string.count == 1 ? string.first : nil
            }
        }
    }

    private static func source(id: String) -> TISInputSource? {
        sources(matching: [kTISPropertyInputSourceID: id as CFString]).first
    }

    private static func sources(matching filter: [CFString: CFString]) -> [TISInputSource] {
        guard let list = TISCreateInputSourceList(filter as CFDictionary, true)?.takeRetainedValue() else { return [] }
        return list as? [TISInputSource] ?? []
    }

    private static func property<T: AnyObject>(_ key: CFString, of source: TISInputSource) -> T? {
        guard let value = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<T>.fromOpaque(value).takeUnretainedValue()
    }
}

enum KeyboardLayoutCatalogError: InterfaceLocalizedError {
    case sourceUnavailable
    case cannotBuildMapping
    case cannotEnableSource
    case cannotSelectSource

    func message(using strings: InterfaceStrings) -> String {
        switch self {
        case .sourceUnavailable:
            strings.text("This layout is unavailable. Check Input Sources in Keyboard settings.")
        case .cannotBuildMapping:
            strings.text("The keys in the selected layouts could not be matched.")
        case .cannotEnableSource:
            strings.text("macOS could not enable the target keyboard layout.")
        case .cannotSelectSource:
            strings.text("macOS could not switch to the target keyboard layout.")
        }
    }
}
