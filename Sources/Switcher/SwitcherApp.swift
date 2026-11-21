import AppKit
import SwiftUI

@main
struct SwitcherApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("Switcher", image: "MenuBarIcon") {
            MenuBarContentView()
                .environment(delegate.model)
                .environment(\.locale, delegate.model.strings.locale)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView()
                .environment(delegate.model)
                .environment(\.locale, delegate.model.strings.locale)
        }
        .defaultSize(width: 540, height: 440)
        .windowResizability(.contentSize)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        NotificationCenter.default.addObserver(
            self, selector: #selector(systemLocaleChanged(_:)),
            name: NSLocale.currentLocaleDidChangeNotification, object: nil
        )
    }

    @objc private nonisolated func systemLocaleChanged(_ notification: Notification) {
        Task { @MainActor in model.refreshInterfaceLanguage() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.refreshSystemState()
        model.refreshLayouts()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
