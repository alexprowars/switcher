import Carbon
import Foundation

final class GlobalHotKeyManager {
    var onPressed: (() -> Void)?

    private var eventHandler: EventHandlerRef?
    private var hotKey: EventHotKeyRef?
    private var handlerInstallationStatus: OSStatus = noErr
    private let signature: OSType = 0x53575443 // SWTC

    init() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        handlerInstallationStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            Self.eventHandlerCallback,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
    }

    deinit {
        unregister()
        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
    }

    func register(_ configuration: HotKeyConfiguration) throws {
        guard handlerInstallationStatus == noErr else {
            throw HotKeyRegistrationError(status: handlerInstallationStatus)
        }

        unregister()

        let identifier = EventHotKeyID(signature: signature, id: 1)
        var registeredHotKey: EventHotKeyRef?
        let status = RegisterEventHotKey(
            configuration.keyCode,
            configuration.modifiers,
            identifier,
            GetApplicationEventTarget(),
            0,
            &registeredHotKey
        )

        guard status == noErr else {
            throw HotKeyRegistrationError(status: status)
        }

        hotKey = registeredHotKey
    }

    private func unregister() {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
    }

    private func handleHotKeyPress() {
        onPressed?()
    }

    private static let eventHandlerCallback: EventHandlerUPP = { _, _, userData in
        guard let userData else { return OSStatus(eventNotHandledErr) }
        let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
        manager.handleHotKeyPress()
        return noErr
    }
}

struct HotKeyRegistrationError: LocalizedError {
    let status: OSStatus

    var errorDescription: String? {
        if status == OSStatus(eventHotKeyExistsErr) {
            return "Это сочетание уже занято другим приложением."
        }
        return "Системе не удалось зарегистрировать сочетание клавиш (код \(status))."
    }
}
