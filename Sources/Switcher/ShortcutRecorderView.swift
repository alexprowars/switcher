import AppKit
import Carbon
import SwiftUI

struct ShortcutRecorderView: NSViewRepresentable {
    let shortcut: HotKeyConfiguration
    let strings: InterfaceStrings
    let onChange: (HotKeyConfiguration) -> Void

    func makeNSView(context: Context) -> ShortcutRecorderButton {
        ShortcutRecorderButton(shortcut: shortcut, strings: strings)
    }

    func updateNSView(_ button: ShortcutRecorderButton, context: Context) {
        button.update(shortcut: shortcut, strings: strings)
        button.onChange = onChange
    }

    // Carbon delivers the current global shortcut before the recorder sees a keyDown.
    static func finishRecordingCurrentShortcut() -> Bool {
        guard let button = NSApp.keyWindow?.firstResponder as? ShortcutRecorderButton,
              button.isRecording else { return false }
        button.finishRecording()
        return true
    }
}

final class ShortcutRecorderButton: NSButton {
    private var shortcut: HotKeyConfiguration
    private var strings: InterfaceStrings
    var onChange: ((HotKeyConfiguration) -> Void)?
    private(set) var isRecording = false
    private var monitor: Any?

    init(shortcut: HotKeyConfiguration, strings: InterfaceStrings) {
        self.shortcut = shortcut
        self.strings = strings
        super.init(frame: .zero)
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil)
        imagePosition = .imageLeading
        target = self
        action = #selector(toggleRecording)
        updateLabel()
    }

    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }

    @objc private func toggleRecording() {
        guard !isRecording else { finishRecording(); return }
        guard window?.makeFirstResponder(self) == true else { return }
        isRecording = true
        updateLabel()

        // Intercept only this focused control's keys, before the menu handles ⌘ shortcuts.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, window.isKeyWindow,
                  window.firstResponder === self, event.window === window else { return event }
            return self.record(event) ? nil : event
        }
    }

    fileprivate func finishRecording() {
        guard isRecording else { return }
        isRecording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        updateLabel()
    }

    private func record(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if event.keyCode == kVK_Tab, flags.isEmpty || flags == .shift {
            finishRecording()
            return false
        }
        if event.keyCode == kVK_Escape, flags.isEmpty {
            finishRecording()
            return true
        }
        guard !event.isARepeat else { return true }
        guard let replacement = HotKeyConfiguration.from(event: event) else {
            NSSound.beep()
            return true
        }
        finishRecording()
        onChange?(replacement)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if !isRecording, (event.keyCode == kVK_Return || event.keyCode == kVK_Space),
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            if !event.isARepeat { toggleRecording() }
        } else {
            super.keyDown(with: event)
        }
    }

    override func resignFirstResponder() -> Bool {
        finishRecording()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        finishRecording()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
        if let newWindow {
            center.addObserver(self, selector: #selector(windowResignedKey),
                               name: NSWindow.didResignKeyNotification, object: newWindow)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    @objc private func windowResignedKey(_ notification: Notification) { finishRecording() }

    func update(shortcut: HotKeyConfiguration, strings: InterfaceStrings) {
        self.shortcut = shortcut
        self.strings = strings
        updateLabel()
    }

    private func updateLabel() {
        title = isRecording ? strings.text("Press a shortcut…") : shortcut.displayName(using: strings)
        toolTip = isRecording ? strings.text("Press Escape to cancel") : strings.text("Change keyboard shortcut")
        setAccessibilityLabel(strings.text("Keyboard shortcut"))
        setAccessibilityValue(title)
        let help = isRecording
            ? strings.text("Enter a new shortcut. Press Escape to cancel.")
            : strings.text("Press to change the shortcut.")
        setAccessibilityHelp(help)
    }
}
