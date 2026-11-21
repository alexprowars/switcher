import Foundation

enum InterfaceLanguage: String, CaseIterable {
    case system, en, ru
}

struct InterfaceStrings: Equatable, Sendable {
    let languageCode: String

    static var system: Self { Self(language: .system) }

    #if SWIFT_PACKAGE
    static let resourceBundle = Bundle.module
    #else
    static let resourceBundle = Bundle.main
    #endif

    private static let bundles = ["en", "ru"].reduce(into: [String: Bundle]()) { result, code in
        if let url = resourceBundle.url(forResource: code, withExtension: "lproj") {
            result[code] = Bundle(url: url)
        }
    }

    init(language: InterfaceLanguage, preferredLanguages: [String] = Locale.preferredLanguages) {
        switch language {
        case .en, .ru:
            languageCode = language.rawValue
        case .system:
            languageCode = preferredLanguages.lazy.compactMap {
                Locale.Language(identifier: $0).languageCode?.identifier
            }.first { $0 == "en" || $0 == "ru" } ?? "en"
        }
    }

    var locale: Locale { Locale(identifier: languageCode) }

    func text(_ key: String) -> String {
        Self.bundles[languageCode]?.localizedString(forKey: key, value: key, table: nil) ?? key
    }

    func format(_ key: String, _ argument: CVarArg) -> String {
        String(format: text(key), arguments: [argument])
    }

    func describe(_ error: any Error) -> String {
        if let localized = error as? any InterfaceLocalizedError {
            return localized.message(using: self)
        }
        let systemError = error as NSError
        return format("macOS reported an error (%@).", "\(systemError.domain) \(systemError.code)")
    }
}

protocol InterfaceLocalizedError: LocalizedError {
    func message(using strings: InterfaceStrings) -> String
}

extension InterfaceLocalizedError {
    var errorDescription: String? { message(using: .system) }
}
