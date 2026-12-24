import AppKit
@preconcurrency import ApplicationServices
import Carbon.HIToolbox

@MainActor
final class SelectedTextService {
    private var isConverting = false

    var isAccessibilityGranted: Bool { AXIsProcessTrusted() }

    func requestAccessibilityAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func convertSelectedText(using converter: LayoutConverter) async throws -> KeyboardLayoutDirection {
        guard isAccessibilityGranted else { throw SelectedTextError.accessibilityPermissionMissing }
        guard !isConverting else { throw SelectedTextError.busy }
        isConverting = true
        defer { isConverting = false }

        return try await convertSelectedText(in: EditingTarget(), using: converter, pasteboard: .general)
    }

    func convertSelectedText(
        in target: some SelectionTarget, using converter: LayoutConverter, pasteboard: NSPasteboard
    ) async throws -> KeyboardLayoutDirection {
        let selectedText = target.selectedText
        guard selectedText != "", target.range?.length != 0 else { throw SelectedTextError.noSelection }

        // Codex can acknowledge an AXSelectedText write without editing the composer.
        // Paste once into the existing selection, without first attempting that write.
        if let selectedText, target.bundleIdentifier != "com.openai.codex" {
            guard let replacement = converter.replacement(for: selectedText) else {
                throw SelectedTextError.nothingToConvert
            }
            try target.checkFocus(checkRange: true)
            if try target.setSelectedText(replacement.text) {
                if try await replacementApplied(in: target, original: selectedText, replacement: replacement.text) {
                    return replacement.direction
                }
                // Retry only when the original text is still selected at the same location.
                guard target.range != nil else { throw SelectedTextError.replacementFailed }
            }
        }

        return try await pasteReplacement(for: target, knownText: selectedText, converter: converter, on: pasteboard)
    }

    private func pasteReplacement(
        for target: some SelectionTarget, knownText: String?, converter: LayoutConverter, on board: NSPasteboard
    ) async throws -> KeyboardLayoutDirection {
        let snapshot = try PasteboardSnapshot(board)
        var ownedRevision: Int?
        defer {
            if let ownedRevision { snapshot.restore(to: board, ifUnchangedSince: ownedRevision) }
        }

        var expectedRevision = snapshot.revision
        let text: String
        if let knownText {
            text = knownText
        } else {
            try target.checkFocus(checkRange: true)
            guard board.changeCount == expectedRevision else { throw SelectedTextError.clipboardChanged }
            try target.sendCommand(.copy)
            let deadline = ContinuousClock.now + .milliseconds(750)
            while board.changeCount == expectedRevision, .now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            try target.checkFocus(checkRange: true)
            let copyRevision = board.changeCount
            guard copyRevision != expectedRevision else { throw SelectedTextError.noSelection }
            // Copy normally provides no owner PID. Some clipboard tools include the source bundle.
            if let source = board.string(forType: .init("org.nspasteboard.source")), !source.isEmpty,
               source != target.bundleIdentifier {
                throw SelectedTextError.clipboardChanged
            }
            guard let copied = board.string(forType: .string), !copied.isEmpty else {
                throw SelectedTextError.noSelection
            }
            try target.checkFocus(checkRange: true)
            guard board.changeCount == copyRevision else { throw SelectedTextError.clipboardChanged }
            ownedRevision = copyRevision
            expectedRevision = copyRevision
            text = copied
        }

        guard let replacement = converter.replacement(for: text) else { throw SelectedTextError.nothingToConvert }
        let payload = PastePayload(replacement.text)
        let item = NSPasteboardItem()
        guard item.setDataProvider(payload, forTypes: [.string]) else { throw SelectedTextError.clipboardUnavailable }
        // A transient item is a hint to clipboard history tools to ignore this temporary text.
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))

        try target.checkFocus(checkRange: true)
        if let knownText, target.selectedText != knownText { throw SelectedTextError.focusChanged }
        guard board.changeCount == expectedRevision else { throw SelectedTextError.clipboardChanged }
        ownedRevision = board.prepareForNewContents(with: .currentHostOnly)
        guard board.writeObjects([item]) else { throw SelectedTextError.clipboardUnavailable }
        let pasteRevision = board.changeCount
        ownedRevision = pasteRevision
        try target.checkFocus(checkRange: true)
        if let knownText, target.selectedText != knownText { throw SelectedTextError.focusChanged }
        guard board.changeCount == pasteRevision else { throw SelectedTextError.clipboardChanged }
        try target.sendCommand(.paste)

        // Give the editor time to process the event, including editors with asynchronous paste.
        let deadline = ContinuousClock.now + .seconds(2)
        try await Task.sleep(for: .milliseconds(160))
        while !payload.wasRead, board.changeCount == pasteRevision, .now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        guard payload.wasRead else {
            throw board.changeCount == pasteRevision ? SelectedTextError.replacementFailed : .clipboardChanged
        }

        guard try await replacementApplied(in: target, original: text, replacement: replacement.text) else {
            throw SelectedTextError.replacementFailed
        }
        return replacement.direction
    }

    private func replacementApplied(
        in target: some SelectionTarget, original: String, replacement: String
    ) async throws -> Bool {
        // An asynchronous editor can expose the old selection briefly after accepting a write.
        let deadline = ContinuousClock.now + .milliseconds(250)
        while true {
            try target.checkFocus(checkRange: false)
            guard let current = target.selectedText, !current.isEmpty else { return true }
            if current == replacement {
                target.finishSelection(replacement: replacement)
                return true
            }
            guard current == original else { throw SelectedTextError.focusChanged }
            try target.checkFocus(checkRange: true)
            guard .now < deadline else { return false }
            try await Task.sleep(for: .milliseconds(25))
        }
    }
}

@MainActor
protocol SelectionTarget {
    var bundleIdentifier: String? { get }
    var range: CFRange? { get }
    var selectedText: String? { get }
    func checkFocus(checkRange: Bool) throws
    func setSelectedText(_ text: String) throws -> Bool
    func finishSelection(replacement: String)
    func sendCommand(_ command: EditingCommand) throws
}

@MainActor
private struct EditingTarget: SelectionTarget {
    let pid: pid_t
    let bundleIdentifier: String?
    let app: AXUIElement
    let element: AXUIElement?
    let window: AXUIElement?
    let range: CFRange?
    var selectedText: String? { element?.selectedText }

    init() throws {
        guard let frontmost = NSWorkspace.shared.frontmostApplication else {
            throw SelectedTextError.focusChanged
        }
        pid = frontmost.processIdentifier
        bundleIdentifier = frontmost.bundleIdentifier
        app = AXUIElementCreateApplication(pid)
        element = app.child(kAXFocusedUIElementAttribute)
        window = app.child(kAXFocusedWindowAttribute)
        try Self.checkEditable(element)
        range = element?.selectedRange
    }

    func checkFocus(checkRange: Bool) throws {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            throw SelectedTextError.focusChanged
        }
        let current = app.child(kAXFocusedUIElementAttribute)
        try Self.checkEditable(current)
        guard current == element, app.child(kAXFocusedWindowAttribute) == window else {
            throw SelectedTextError.focusChanged
        }
        if checkRange, let range {
            guard let currentRange = current?.selectedRange,
                  currentRange.location == range.location, currentRange.length == range.length else {
                throw SelectedTextError.focusChanged
            }
        }
    }

    private static func checkEditable(_ element: AXUIElement?) throws {
        guard !IsSecureEventInputEnabled(),
              element?.attribute(kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole else {
            throw SelectedTextError.secureField
        }
        if element?.attribute(kAXIsEditableAttribute) as? Bool == false {
            throw SelectedTextError.readOnly
        }
    }

    func setSelectedText(_ text: String) throws -> Bool {
        guard let element else { return false }
        var settable = DarwinBoolean(false)
        let attribute = kAXSelectedTextAttribute as CFString
        guard AXUIElementIsAttributeSettable(element, attribute, &settable) == .success, settable.boolValue else {
            return false
        }
        switch AXUIElementSetAttributeValue(element, attribute, text as CFString) {
        case .success: return true
        case .attributeUnsupported, .notImplemented: return false
        default:
            // A timeout can arrive after the editor has already applied the change.
            throw SelectedTextError.replacementFailed
        }
    }

    func finishSelection(replacement: String) {
        guard let element, range == nil || element.selectedRange?.location == range?.location else { return }
        element.finishSelection(start: range?.location, replacement: replacement)
    }

    func sendCommand(_ command: EditingCommand) throws {
        guard let layout = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let key = command.keyCode(in: layout) else { throw SelectedTextError.commandUnavailable }
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else {
            throw SelectedTextError.replacementFailed
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        up.postToPid(pid)
    }
}

enum EditingCommand: String {
    case copy = "c"
    case paste = "v"

    @MainActor
    func keyCode(in source: TISInputSource) -> CGKeyCode? {
        guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        let keyboardType = UInt32(LMGetKbdType())
        let expected = rawValue.utf16.first
        return withExtendedLifetime(data) {
            // Command can select its own map, e.g. Dvorak vs. Dvorak – QWERTY ⌘.
            for key: UInt16 in 0...50 {
                var state: UInt32 = 0
                var length = 0
                var character: UniChar = 0
                let status = UCKeyTranslate(
                    layout, key, UInt16(kUCKeyActionDown), UInt32(cmdKey) >> 8, keyboardType,
                    0, &state, 1, &length, &character
                )
                if status == noErr, state == 0, length == 1, character == expected { return key }
            }
            return nil
        }
    }
}

private extension AXUIElement {
    func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value
    }

    func child(_ name: String) -> AXUIElement? {
        guard let value = attribute(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    var selectedText: String? {
        let value = attribute(kAXSelectedTextAttribute)
        let direct = (value as? String) ?? (value as? NSAttributedString)?.string
        if let direct, !direct.isEmpty { return direct }
        guard var range = selectedRange, range.length > 0,
              let parameter = AXValueCreate(.cfRange, &range) else { return direct }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            self, kAXStringForRangeParameterizedAttribute as CFString, parameter, &result
        ) == .success else { return direct }
        return (result as? String) ?? direct
    }

    var selectedRange: CFRange? {
        guard let value = attribute(kAXSelectedTextRangeAttribute), CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }
        let axValue = value as! AXValue
        var range = CFRange()
        guard AXValueGetType(axValue) == .cfRange, AXValueGetValue(axValue, .cfRange, &range),
              range.location >= 0, range.length >= 0 else { return nil }
        return range
    }

    func finishSelection(start: CFIndex?, replacement: String) {
        let end: Int
        if let start {
            end = start + replacement.utf16.count
        } else if let range = selectedRange, range.length > 0 {
            end = range.location + range.length
        } else {
            return
        }
        var caret = CFRange(location: end, length: 0)
        if let value = AXValueCreate(.cfRange, &caret) {
            AXUIElementSetAttributeValue(self, kAXSelectedTextRangeAttribute as CFString, value)
        }
    }
}

private final class PastePayload: NSObject, NSPasteboardItemDataProvider {
    private let text: String
    private let lock = NSLock()
    private var delivered = false
    var wasRead: Bool { lock.withLock { delivered } }

    init(_ text: String) { self.text = text }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        if item.setString(text, forType: type) {
            lock.withLock { delivered = true }
        }
    }
}

struct PasteboardSnapshot {
    let revision: Int
    private let items: [NSPasteboardItem]

    init(_ board: NSPasteboard) throws {
        revision = board.changeCount
        if #available(macOS 15.4, *), board.accessBehavior == .alwaysDeny {
            throw SelectedTextError.clipboardUnavailable
        }
        let originals: [NSPasteboardItem]
        if let readableItems = board.pasteboardItems {
            originals = readableItems
        } else if board.types?.isEmpty == true {
            originals = []
        } else {
            throw SelectedTextError.clipboardUnavailable
        }
        items = try originals.map { original in
            let copy = NSPasteboardItem()
            for type in original.types {
                guard let data = original.data(forType: type), copy.setData(data, forType: type) else {
                    throw SelectedTextError.clipboardUnavailable
                }
            }
            return copy
        }
        guard board.changeCount == revision else { throw SelectedTextError.clipboardChanged }
    }

    func restore(to board: NSPasteboard, ifUnchangedSince revision: Int) {
        guard board.changeCount == revision else { return }
        board.clearContents()
        if !items.isEmpty { board.writeObjects(items) }
    }
}

enum SelectedTextError: InterfaceLocalizedError {
    case accessibilityPermissionMissing, noSelection, nothingToConvert, busy
    case focusChanged, secureField, readOnly, replacementFailed, clipboardUnavailable, clipboardChanged, commandUnavailable

    func message(using strings: InterfaceStrings) -> String {
        switch self {
        case .accessibilityPermissionMissing:
            strings.text("Allow Switcher in Accessibility settings.")
        case .noSelection:
            strings.text("Select the text you want to correct.")
        case .nothingToConvert:
            strings.text("The selection contains no characters to convert.")
        case .busy:
            strings.text("The previous correction is still in progress.")
        case .focusChanged:
            strings.text("The focus or selection changed. Select the text again.")
        case .secureField:
            strings.text("Text correction is unavailable in secure fields.")
        case .readOnly:
            strings.text("This field is read-only.")
        case .replacementFailed:
            strings.text("The app did not confirm that it replaced the text.")
        case .clipboardUnavailable:
            strings.text("The clipboard contents could not be saved before replacing the text.")
        case .clipboardChanged:
            strings.text("The clipboard contents changed during the correction.")
        case .commandUnavailable:
            strings.text("The copy or paste key could not be found in the current keyboard layout.")
        }
    }
}
