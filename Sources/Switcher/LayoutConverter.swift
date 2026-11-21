enum KeyboardLayoutDirection: Equatable, Sendable {
    case englishToRussian
    case russianToEnglish
}

/// Characters produced by each physical key, in the same order for both layouts.
struct PhysicalKeyboardLayout: Sendable {
    struct Key: Sendable {
        let plain: Character?
        let shifted: Character?
    }

    let keys: [Key]

    // ANSI rows from left to right. The extra ISO key goes last so that it
    // cannot shadow a normal key when both produce the same character.
    private static let keyCodes: [UInt16] = [
        50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24,
        12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42,
        0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39,
        6, 7, 8, 9, 11, 45, 46, 43, 47, 44, 10
    ]

    init(translate: (UInt16, Bool) -> Character?) {
        keys = Self.keyCodes.map { code in
            Key(plain: translate(code, false), shifted: translate(code, true))
        }
    }

    private init(plain: String, shifted: String) {
        keys = zip(plain, shifted).map { Key(plain: $0, shifted: $1) }
    }

    static let us = Self(
        plain: #"`1234567890-=qwertyuiop[]\asdfghjkl;'zxcvbnm,./"#,
        shifted: #"~!@#$%^&*()_+QWERTYUIOP{}|ASDFGHJKL:"ZXCVBNM<>?"#
    )
    static let russianPC = Self(
        plain: #"ё1234567890-=йцукенгшщзхъ\фывапролджэячсмитьбю."#,
        shifted: #"Ё!"№;%:?*()_+ЙЦУКЕНГШЩЗХЪ/ФЫВАПРОЛДЖЭЯЧСМИТЬБЮ,"#
    )
}

struct LayoutConverter: Sendable {
    static let russianPCAndUS = Self(english: .us, russian: .russianPC)

    private let englishToRussian: [Character: Character]
    private let russianToEnglish: [Character: Character]
    private let englishLetters: Set<Character>
    private let russianLetters: Set<Character>

    init(english: PhysicalKeyboardLayout, russian: PhysicalKeyboardLayout) {
        var forward: [Character: Character] = [:]
        var reverse: [Character: Character] = [:]

        func add(_ english: Character?, _ russian: Character?) {
            guard let english, let russian else { return }
            if forward[english] == nil { forward[english] = russian }
            if reverse[russian] == nil { reverse[russian] = english }
        }

        for (source, target) in zip(english.keys, russian.keys) {
            add(source.plain, target.plain)
            add(source.shifted, target.shifted)
        }
        self.init(englishToRussian: forward, russianToEnglish: reverse)
    }

    init(englishToRussian: [Character: Character], russianToEnglish: [Character: Character]) {
        self.englishToRussian = englishToRussian
        self.russianToEnglish = russianToEnglish
        let english = Set(englishToRussian.keys.filter(\.isLetter))
        let russian = Set(russianToEnglish.keys.filter(\.isLetter))
        englishLetters = english.subtracting(russian)
        russianLetters = russian.subtracting(english)
    }

    var supportsBothDirections: Bool {
        !englishLetters.isEmpty && !russianLetters.isEmpty
    }

    private func direction(in text: String) -> KeyboardLayoutDirection? {
        var balance = 0
        var first: KeyboardLayoutDirection?
        for character in text {
            if englishLetters.contains(character) {
                balance += 1
                if first == nil { first = .englishToRussian }
            } else if russianLetters.contains(character) {
                balance -= 1
                if first == nil { first = .russianToEnglish }
            }
        }
        if balance > 0 { return .englishToRussian }
        if balance < 0 { return .russianToEnglish }
        return first
    }

    static func detectedDirection(in text: String) -> KeyboardLayoutDirection? {
        russianPCAndUS.direction(in: text)
    }

    func replacement(for text: String) -> (text: String, direction: KeyboardLayoutDirection)? {
        guard let direction = direction(in: text) else { return nil }
        let converted = convert(text, direction: direction)
        guard converted != text else { return nil }
        return (converted, direction)
    }

    func convert(_ text: String) -> String {
        replacement(for: text)?.text ?? text
    }

    func convert(_ text: String, direction: KeyboardLayoutDirection) -> String {
        let mapping = direction == .englishToRussian ? englishToRussian : russianToEnglish
        var result = ""
        result.reserveCapacity(text.utf8.count)
        for character in text {
            result.append(mapping[character] ?? character)
        }
        return result
    }
}
