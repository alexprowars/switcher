import AppKit
import ApplicationServices
import Foundation

@MainActor
final class SelectedTextService {
    var isAccessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    func requestAccessibilityAccess() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func openAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    func convertSelectedText(
        using converter: LayoutConverter
    ) async throws -> KeyboardLayoutDirection {
        guard isAccessibilityGranted else {
            throw SelectedTextError.accessibilityPermissionMissing
        }

        switch replaceUsingAccessibilityAPI(converter: converter) {
        case let .replaced(direction):
            return direction
        case .noSelection:
            throw SelectedTextError.noSelection
        case .nothingToConvert:
            throw SelectedTextError.nothingToConvert
        case .unsupported:
            return try await replaceUsingClipboardFallback(converter: converter)
        }
    }

    private func replaceUsingAccessibilityAPI(
        converter: LayoutConverter
    ) -> AccessibilityReplacementResult {
        let systemWideElement = AXUIElementCreateSystemWide()
        var focusedValue: CFTypeRef?
        let focusedError = AXUIElementCopyAttributeValue(
            systemWideElement,
            kAXFocusedUIElementAttribute as CFString,
            &focusedValue
        )

        guard
            focusedError == .success,
            let focusedValue,
            CFGetTypeID(focusedValue) == AXUIElementGetTypeID()
        else {
            return .unsupported
        }

        let focusedElement = focusedValue as! AXUIElement
        var selectedValue: CFTypeRef?
        let selectionError = AXUIElementCopyAttributeValue(
            focusedElement,
            kAXSelectedTextAttribute as CFString,
            &selectedValue
        )

        guard selectionError == .success else { return .unsupported }

        let selectedText: String?
        if let string = selectedValue as? String {
            selectedText = string
        } else if let attributedString = selectedValue as? NSAttributedString {
            selectedText = attributedString.string
        } else {
            selectedText = nil
        }

        guard let selectedText, !selectedText.isEmpty else { return .noSelection }

        guard let direction = LayoutConverter.detectedDirection(in: selectedText) else {
            return .nothingToConvert
        }

        let convertedText = converter.convert(selectedText, direction: direction)
        guard convertedText != selectedText else { return .nothingToConvert }

        var isSettable = DarwinBoolean(false)
        let settableError = AXUIElementIsAttributeSettable(
            focusedElement,
            kAXSelectedTextAttribute as CFString,
            &isSettable
        )

        guard settableError == .success, isSettable.boolValue else { return .unsupported }

        let replacementError = AXUIElementSetAttributeValue(
            focusedElement,
            kAXSelectedTextAttribute as CFString,
            convertedText as CFTypeRef
        )

        return replacementError == .success ? .replaced(direction) : .unsupported
    }

    private func replaceUsingClipboardFallback(
        converter: LayoutConverter
    ) async throws -> KeyboardLayoutDirection {
        let pasteboard = NSPasteboard.general
        let snapshot = PasteboardSnapshot(pasteboard: pasteboard)
        defer { snapshot.restore(to: pasteboard) }

        let marker = "Switcher-marker-\(UUID().uuidString)"
        pasteboard.clearContents()
        pasteboard.setString(marker, forType: .string)
        let markerChangeCount = pasteboard.changeCount

        try await Task.sleep(nanoseconds: 70_000_000)
        postCommandKey(keyCode: 8) // C

        for _ in 0..<12 {
            if pasteboard.changeCount != markerChangeCount { break }
            try await Task.sleep(nanoseconds: 25_000_000)
        }

        guard
            pasteboard.changeCount != markerChangeCount,
            let selectedText = pasteboard.string(forType: .string),
            !selectedText.isEmpty,
            selectedText != marker
        else {
            throw SelectedTextError.noSelection
        }

        guard let direction = LayoutConverter.detectedDirection(in: selectedText) else {
            throw SelectedTextError.nothingToConvert
        }

        let convertedText = converter.convert(selectedText, direction: direction)
        guard convertedText != selectedText else {
            throw SelectedTextError.nothingToConvert
        }

        pasteboard.clearContents()
        pasteboard.setString(convertedText, forType: .string)
        postCommandKey(keyCode: 9) // V
        try await Task.sleep(nanoseconds: 160_000_000)
        return direction
    }

    private func postCommandKey(keyCode: CGKeyCode) {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        keyDown?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)

        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        keyUp?.flags = .maskCommand
        keyUp?.post(tap: .cghidEventTap)
    }
}

private enum AccessibilityReplacementResult {
    case replaced(KeyboardLayoutDirection)
    case noSelection
    case nothingToConvert
    case unsupported
}

enum SelectedTextError: LocalizedError {
    case accessibilityPermissionMissing
    case noSelection
    case nothingToConvert

    var errorDescription: String? {
        switch self {
        case .accessibilityPermissionMissing:
            "Разрешите Switcher в настройках Универсального доступа."
        case .noSelection:
            "Не удалось прочитать выделенный текст."
        case .nothingToConvert:
            "В выделении нет текста в русской или английской раскладке."
        }
    }
}

private struct PasteboardSnapshot {
    private let items: [[NSPasteboard.PasteboardType: Data]]

    init(pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            Dictionary(
                uniqueKeysWithValues: item.types.compactMap { type in
                    item.data(forType: type).map { (type, $0) }
                }
            )
        }
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }

        let restoredItems: [NSPasteboardItem] = items.map { representations in
            let item = NSPasteboardItem()
            for (type, data) in representations {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(restoredItems)
    }
}
