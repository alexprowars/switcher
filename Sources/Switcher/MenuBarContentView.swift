import AppKit
import SwiftUI

struct MenuBarContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button(action: model.convertSelectedText) {
            if model.hotKeyRegistered {
                Text(model.strings.format("Correct Selection  %@", model.hotKey.displayName(using: model.strings)))
            } else {
                Text(model.strings.text("Correct Selection"))
            }
        }
        .disabled(model.isConverting)
        .onAppear { model.refreshSystemState() }

        if !model.hotKeyRegistered, let error = model.hotKeyErrorMessage {
            Text(verbatim: error)
        }

        if !model.accessibilityGranted {
            Button(model.strings.text("Allow Access to Selected Text…"), action: model.requestAccessibilityAccess)
        }

        if let status = model.lastStatusMessage {
            Text(verbatim: status)
        }

        Divider()

        Button(model.strings.text("Settings…")) {
            openSettings()
            NSApp.activate()
        }
        .keyboardShortcut(",", modifiers: .command)

        Button(model.strings.text("Quit Switcher")) {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }
}
