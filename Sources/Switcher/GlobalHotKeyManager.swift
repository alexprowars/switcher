import Carbon
import Foundation

@MainActor
final class GlobalHotKeyManager {
    var onPressed: (() -> Void)?

    private static let signature: OSType = 0x53575443 // SWTC
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private var configuration: HotKeyConfiguration?
    private var activeID: UInt32 = 0
    private var isPressed = false

    func register(_ configuration: HotKeyConfiguration) throws {
        guard configuration != self.configuration else { return }
        guard configuration.isValid else { throw HotKeyRegistrationError(status: OSStatus(paramErr)) }
        if handler == nil { try installHandler() }

        let id = EventHotKeyID(signature: Self.signature, id: activeID &+ 1)
        var replacement: EventHotKeyRef?
        let status = RegisterEventHotKey(
            configuration.keyCode, configuration.modifiers, id,
            GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &replacement
        )
        guard status == noErr, let replacement else { throw HotKeyRegistrationError(status: status) }

        if let registration { UnregisterEventHotKey(registration) }
        registration = replacement
        activeID = id.id
        isPressed = false
        self.configuration = configuration
    }

    private func installHandler() throws {
        var types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(
            GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                let result = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id
                )
                guard result == noErr else { return OSStatus(eventNotHandledErr) }
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(context).takeUnretainedValue()
                // Carbon dispatches application-target keyboard events on the main event loop.
                return MainActor.assumeIsolated { manager.handle(id, pressed: pressed) }
            }, types.count, &types, Unmanaged.passUnretained(self).toOpaque(), &handler
        )
        guard status == noErr else { throw HotKeyRegistrationError(status: status) }
    }

    private func handle(_ id: EventHotKeyID, pressed: Bool) -> OSStatus {
        guard id.signature == Self.signature, id.id == activeID, registration != nil else {
            return OSStatus(eventNotHandledErr)
        }
        let firstPress = pressed && !isPressed
        isPressed = pressed
        if firstPress { onPressed?() }
        return noErr
    }

    isolated deinit {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
    }
}

struct HotKeyRegistrationError: InterfaceLocalizedError {
    let status: OSStatus

    func message(using strings: InterfaceStrings) -> String {
        switch status {
        case OSStatus(eventHotKeyExistsErr):
            strings.text("This shortcut is already in use. Choose another one.")
        case OSStatus(paramErr):
            strings.text("Choose a key together with ⌘, ⌥, ⌃, or ⇧.")
        default:
            strings.format("macOS could not register the keyboard shortcut (error %d).", status)
        }
    }
}
