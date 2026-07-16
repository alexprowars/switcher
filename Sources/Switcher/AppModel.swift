import AppKit
import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var hotKey: HotKeyConfiguration
    @Published private(set) var englishLayouts: [KeyboardLayoutDescriptor]
    @Published private(set) var russianLayouts: [KeyboardLayoutDescriptor]
    @Published private(set) var selectedEnglishLayoutID: String
    @Published private(set) var selectedRussianLayoutID: String
    @Published private(set) var switchLayoutAfterConversion: Bool
    @Published private(set) var launchAtLogin = false
    @Published private(set) var accessibilityGranted = false
    @Published private(set) var hotKeyErrorMessage: String?
    @Published private(set) var layoutErrorMessage: String?
    @Published private(set) var lastStatusMessage: String?
    @Published var alert: AppAlert?

    private let defaults: UserDefaults
    private let hotKeyManager = GlobalHotKeyManager()
    private let selectedTextService = SelectedTextService()
    private let loginItemService = LoginItemService()
    private let layoutCatalog: KeyboardLayoutCatalog
    private var layoutConverter: LayoutConverter
    private var didStart = false

    private static let hotKeyDefaultsKey = "selectedTextHotKey"
    private static let englishLayoutDefaultsKey = "englishKeyboardLayoutID"
    private static let russianLayoutDefaultsKey = "russianKeyboardLayoutID"
    private static let switchLayoutAfterConversionDefaultsKey = "switchLayoutAfterConversion"

    private init() {
        let defaults = UserDefaults.standard
        let catalog = KeyboardLayoutCatalog()

        self.defaults = defaults
        layoutCatalog = catalog
        switchLayoutAfterConversion = defaults.bool(
            forKey: Self.switchLayoutAfterConversionDefaultsKey
        )
        englishLayouts = catalog.englishLayouts
        russianLayouts = catalog.russianLayouts
        selectedEnglishLayoutID = Self.resolveLayoutID(
            savedID: defaults.string(forKey: Self.englishLayoutDefaultsKey),
            layouts: catalog.englishLayouts,
            preferredIDs: [
                "com.apple.keylayout.ABC",
                "com.apple.keylayout.US",
                KeyboardLayoutCatalog.builtInEnglishID
            ]
        )
        selectedRussianLayoutID = Self.resolveLayoutID(
            savedID: defaults.string(forKey: Self.russianLayoutDefaultsKey),
            layouts: catalog.russianLayouts,
            preferredIDs: [
                "com.apple.keylayout.RussianWin",
                "com.apple.keylayout.Russian",
                KeyboardLayoutCatalog.builtInRussianID
            ]
        )
        layoutConverter = .russianPCAndUS

        if
            let data = defaults.data(forKey: Self.hotKeyDefaultsKey),
            let savedHotKey = try? JSONDecoder().decode(HotKeyConfiguration.self, from: data)
        {
            hotKey = savedHotKey
        } else {
            hotKey = .default
        }

        do {
            layoutConverter = try catalog.makeConverter(
                englishID: selectedEnglishLayoutID,
                russianID: selectedRussianLayoutID
            )
        } catch {
            layoutErrorMessage = error.localizedDescription
        }

        accessibilityGranted = selectedTextService.isAccessibilityGranted
        launchAtLogin = loginItemService.isEnabled
    }

    func start() {
        guard !didStart else { return }
        didStart = true

        hotKeyManager.onPressed = { [weak self] in
            Task { @MainActor in
                self?.convertSelectedText()
            }
        }

        do {
            try hotKeyManager.register(hotKey)
            hotKeyErrorMessage = nil
        } catch {
            hotKeyErrorMessage = error.localizedDescription
        }

        refreshSystemState()
    }

    func setHotKey(_ newHotKey: HotKeyConfiguration) {
        let previousHotKey = hotKey

        do {
            try hotKeyManager.register(newHotKey)
            hotKey = newHotKey
            hotKeyErrorMessage = nil

            if let data = try? JSONEncoder().encode(newHotKey) {
                defaults.set(data, forKey: Self.hotKeyDefaultsKey)
            }
        } catch {
            try? hotKeyManager.register(previousHotKey)
            hotKeyErrorMessage = error.localizedDescription
            alert = AppAlert(
                title: "Не удалось назначить сочетание",
                message: error.localizedDescription
            )
        }
    }

    func setEnglishLayout(_ id: String) {
        updateLayoutPair(englishID: id, russianID: selectedRussianLayoutID)
    }

    func setRussianLayout(_ id: String) {
        updateLayoutPair(englishID: selectedEnglishLayoutID, russianID: id)
    }

    func setSwitchLayoutAfterConversion(_ enabled: Bool) {
        switchLayoutAfterConversion = enabled
        defaults.set(enabled, forKey: Self.switchLayoutAfterConversionDefaultsKey)
    }

    func convertSelectedText() {
        guard selectedTextService.isAccessibilityGranted else {
            accessibilityGranted = false
            selectedTextService.requestAccessibilityAccess()
            lastStatusMessage = "Разрешите Switcher управлять компьютером в настройках Универсального доступа."
            NSSound.beep()
            return
        }

        let converter = layoutConverter
        let shouldSwitchLayout = switchLayoutAfterConversion
        let englishLayoutID = selectedEnglishLayoutID
        let russianLayoutID = selectedRussianLayoutID
        Task { @MainActor [weak self] in
            guard let self else { return }

            do {
                let direction = try await selectedTextService.convertSelectedText(using: converter)

                if shouldSwitchLayout {
                    let targetLayoutID = switch direction {
                    case .englishToRussian:
                        russianLayoutID
                    case .russianToEnglish:
                        englishLayoutID
                    }

                    do {
                        try layoutCatalog.selectLayout(withID: targetLayoutID)
                    } catch {
                        lastStatusMessage = "Текст преобразован, но не удалось переключить раскладку: \(error.localizedDescription)"
                        NSSound.beep()
                        return
                    }
                }

                lastStatusMessage = nil
            } catch {
                lastStatusMessage = error.localizedDescription
                NSSound.beep()
            }
        }
    }

    func requestAccessibilityAccess() {
        selectedTextService.requestAccessibilityAccess()
        refreshSystemState()
    }

    func openAccessibilitySettings() {
        selectedTextService.openAccessibilitySettings()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try loginItemService.setEnabled(enabled)
            launchAtLogin = loginItemService.isEnabled

            if enabled, loginItemService.requiresApproval {
                alert = AppAlert(
                    title: "Нужно подтверждение",
                    message: "Разрешите Switcher в разделе «Объекты входа» системных настроек."
                )
            }
        } catch {
            launchAtLogin = loginItemService.isEnabled
            alert = AppAlert(
                title: "Не удалось изменить автозапуск",
                message: error.localizedDescription
            )
        }
    }

    func openLoginItemsSettings() {
        loginItemService.openSystemSettings()
    }

    func refreshSystemState() {
        accessibilityGranted = selectedTextService.isAccessibilityGranted
        launchAtLogin = loginItemService.isEnabled
    }

    private func updateLayoutPair(englishID: String, russianID: String) {
        guard englishLayouts.contains(where: { $0.id == englishID }) else { return }
        guard russianLayouts.contains(where: { $0.id == russianID }) else { return }

        do {
            let converter = try layoutCatalog.makeConverter(
                englishID: englishID,
                russianID: russianID
            )
            layoutConverter = converter
            selectedEnglishLayoutID = englishID
            selectedRussianLayoutID = russianID
            layoutErrorMessage = nil
            defaults.set(englishID, forKey: Self.englishLayoutDefaultsKey)
            defaults.set(russianID, forKey: Self.russianLayoutDefaultsKey)
        } catch {
            layoutErrorMessage = error.localizedDescription
            alert = AppAlert(
                title: "Не удалось выбрать раскладки",
                message: error.localizedDescription
            )
        }
    }

    private static func resolveLayoutID(
        savedID: String?,
        layouts: [KeyboardLayoutDescriptor],
        preferredIDs: [String]
    ) -> String {
        if let savedID, layouts.contains(where: { $0.id == savedID }) {
            return savedID
        }

        for preferredID in preferredIDs where layouts.contains(where: { $0.id == preferredID }) {
            return preferredID
        }

        return layouts[0].id
    }
}

struct AppAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}
