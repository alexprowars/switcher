import Foundation

enum KeyboardLayoutDirection {
    case englishToRussian
    case russianToEnglish
}

struct LayoutConverter {
    private let englishToRussian: [Character: Character]
    private let russianToEnglish: [Character: Character]

    init(
        englishToRussian: [Character: Character],
        russianToEnglish: [Character: Character]
    ) {
        self.englishToRussian = englishToRussian
        self.russianToEnglish = russianToEnglish
    }

    static let russianPCAndUS: LayoutConverter = {
        let englishLower = Array("`qwertyuiop[]asdfghjkl;'zxcvbnm,./")
        let russianLower = Array("ёйцукенгшщзхъфывапролджэячсмитьбю.")
        let englishUpper = Array("~QWERTYUIOP{}ASDFGHJKL:\"ZXCVBNM<>?")
        let russianUpper = Array("ЁЙЦУКЕНГШЩЗХЪФЫВАПРОЛДЖЭЯЧСМИТЬБЮ,")

        var englishToRussian = Dictionary(
            uniqueKeysWithValues:
                zip(englishLower + englishUpper, russianLower + russianUpper)
        )
        englishToRussian["@"] = "\""
        englishToRussian["#"] = "№"
        englishToRussian["$"] = ";"
        englishToRussian["^"] = ":"
        englishToRussian["&"] = "?"
        englishToRussian["|"] = "/"

        var russianToEnglish = Dictionary(
            uniqueKeysWithValues:
                zip(russianLower + russianUpper, englishLower + englishUpper)
        )
        russianToEnglish["\""] = "@"
        russianToEnglish["№"] = "#"
        russianToEnglish[";"] = "$"
        russianToEnglish[":"] = "^"
        russianToEnglish["?"] = "&"
        russianToEnglish["/"] = "|"

        return LayoutConverter(
            englishToRussian: englishToRussian,
            russianToEnglish: russianToEnglish
        )
    }()

    func convert(_ text: String) -> String {
        guard let direction = Self.detectedDirection(in: text) else { return text }
        return convert(text, direction: direction)
    }

    func convert(_ text: String, direction: KeyboardLayoutDirection) -> String {
        let mapping = direction == .englishToRussian ? englishToRussian : russianToEnglish
        return String(text.map { mapping[$0] ?? $0 })
    }

    static func detectedDirection(in text: String) -> KeyboardLayoutDirection? {
        var latinCount = 0
        var cyrillicCount = 0
        var firstDetectedScript: KeyboardLayoutDirection?

        for scalar in text.unicodeScalars {
            if isLatin(scalar) {
                latinCount += 1
                if firstDetectedScript == nil {
                    firstDetectedScript = .englishToRussian
                }
            } else if isCyrillic(scalar) {
                cyrillicCount += 1
                if firstDetectedScript == nil {
                    firstDetectedScript = .russianToEnglish
                }
            }
        }

        if latinCount > cyrillicCount { return .englishToRussian }
        if cyrillicCount > latinCount { return .russianToEnglish }
        return firstDetectedScript
    }

    private static func isLatin(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0041...0x005A, 0x0061...0x007A:
            true
        default:
            false
        }
    }

    private static func isCyrillic(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0400...0x04FF:
            true
        default:
            false
        }
    }
}
