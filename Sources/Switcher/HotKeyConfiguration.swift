import AppKit
import Carbon

struct HotKeyConfiguration: Codable, Equatable, Sendable {
    let keyCode: UInt32
    let modifiers: UInt32

    static let `default` = Self(keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(cmdKey | optionKey))

    private static let allowedModifiers = UInt32(controlKey | optionKey | shiftKey | cmdKey)
    var isValid: Bool {
        keyCode <= 127 && !(54...63).contains(keyCode) && modifiers != 0 && modifiers & ~Self.allowedModifiers == 0
    }

    @MainActor
    func displayName(using strings: InterfaceStrings) -> String {
        var label = ""
        if modifiers & UInt32(controlKey) != 0 { label += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { label += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { label += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { label += "⌘" }
        let keyName: String = switch keyCode {
        case UInt32(kVK_Space): strings.text("Space")
        case UInt32(kVK_Help): strings.text("Help")
        default: Self.specialKeys[keyCode] ?? printableKeyName ?? strings.format("Key %u", keyCode)
        }
        return label + keyName
    }

    static func from(event: NSEvent) -> Self? {
        guard event.type == .keyDown else { return nil }
        let flags = event.modifierFlags
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        let configuration = Self(keyCode: UInt32(event.keyCode), modifiers: modifiers)
        return configuration.isValid ? configuration : nil
    }

    // Use the user's Latin layout (including Dvorak/AZERTY) even while they type Russian.
    @MainActor
    private var printableKeyName: String? {
        guard let code = UInt16(exactly: keyCode),
              let layout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        let keyboard = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        var deadKeyState: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 8)
        let status = UCKeyTranslate(
            keyboard, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeyState, characters.count, &length, &characters
        )
        guard status == noErr, length > 0 else { return nil }
        let label = String(decoding: characters.prefix(length), as: UTF16.self)
        guard label.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return label.uppercased()
    }

    private static let specialKeys: [UInt32: String] = [
        36: "↩", 48: "⇥", 51: "⌫", 53: "⎋", 71: "⌧", 76: "⌤",
        64: "F17", 79: "F18", 80: "F19", 90: "F20", 96: "F5", 97: "F6", 98: "F7", 99: "F3",
        100: "F8", 101: "F9", 103: "F11", 105: "F13", 106: "F16", 107: "F14", 109: "F10",
        111: "F12", 113: "F15", 115: "↖", 116: "⇞", 117: "⌦", 118: "F4",
        119: "↘", 120: "F2", 121: "⇟", 122: "F1", 123: "←", 124: "→", 125: "↓", 126: "↑"
    ]
}
