import AppKit
import SwiftUI

struct MenuBarContentView: View {
    @Environment(\.openSettings) private var openSettings
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Button("Сменить раскладку — \(model.hotKey.displayName)") {
            model.convertSelectedText()
        }

        if !model.accessibilityGranted {
            Button("Разрешить Универсальный доступ…") {
                model.requestAccessibilityAccess()
                model.openAccessibilitySettings()
            }
        }

        if let status = model.lastStatusMessage {
            Text(status)
        }

        Divider()

        Button("Настройки…") {
            openSettings()
            NSApp.activate(ignoringOtherApps: true)
        }

        Divider()

        Button("Завершить Switcher") {
            NSApp.terminate(nil)
        }
    }
}
