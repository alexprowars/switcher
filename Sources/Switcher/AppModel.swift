import AppKit
import Observation

@MainActor
@Observable
final class AppModel {
    private(set) var hotKey: HotKeyConfiguration
    private(set) var selectedEnglishLayoutID: String
    private(set) var selectedRussianLayoutID: String
    private(set) var switchLayoutAfterConversion: Bool
    private(set) var accessibilityGranted = false
    private(set) var launchAtLogin = false
    private(set) var loginRequiresApproval = false
    private(set) var isConverting = false
    private(set) var hotKeyRegistered = false
    private(set) var interfaceLanguage: InterfaceLanguage
    private(set) var strings: InterfaceStrings
    private var hotKeyError: (any Error)?
    private var layoutError: (any Error)?
    private var status: ConversionStatus?
    var hotKeyErrorMessage: String? { hotKeyError.map(strings.describe) }
    var layoutErrorMessage: String? { layoutError.map(strings.describe) }
    var lastStatusMessage: String? { status?.message(using: strings) }
    var alert: AppAlert?

    var englishLayouts: [KeyboardLayoutDescriptor] { catalog.englishLayouts }
    var russianLayouts: [KeyboardLayoutDescriptor] { catalog.russianLayouts }

    private var catalog: KeyboardLayoutCatalog
    private var converter: LayoutConverter?
    private let defaults: UserDefaults
    private let selection = SelectedTextService()
    private let login = LoginItemService()
    @ObservationIgnored private lazy var shortcuts = GlobalHotKeyManager()
    @ObservationIgnored private var started = false

    // Existing installations already store these keys, including the encoded Carbon shortcut.
    private enum Key {
        static let language = "interfaceLanguage"
        static let hotKey = "selectedTextHotKey"
        static let english = "englishKeyboardLayoutID"
        static let russian = "russianKeyboardLayoutID"
        static let switchInput = "switchLayoutAfterConversion"
    }

    init(defaults: UserDefaults = .standard) {
        let catalog = KeyboardLayoutCatalog()
        let pair = Self.preferredPair(in: catalog, defaults: defaults)
        self.catalog = catalog
        self.defaults = defaults
        let language = defaults.string(forKey: Key.language).flatMap(InterfaceLanguage.init(rawValue:)) ?? .system
        interfaceLanguage = language
        strings = InterfaceStrings(language: language)
        selectedEnglishLayoutID = pair.english
        selectedRussianLayoutID = pair.russian
        switchLayoutAfterConversion = defaults.bool(forKey: Key.switchInput)
        hotKey = defaults.data(forKey: Key.hotKey).flatMap {
            try? JSONDecoder().decode(HotKeyConfiguration.self, from: $0)
        }.flatMap { $0.isValid ? $0 : nil } ?? .default

        do {
            converter = try catalog.makeConverter(englishID: pair.english, russianID: pair.russian)
        } catch {
            layoutError = error
        }
    }

    func start() {
        guard !started else { return }
        started = true
        shortcuts.onPressed = { [weak self] in
            guard !ShortcutRecorderView.finishRecordingCurrentShortcut() else { return }
            self?.convertSelectedText()
        }
        do {
            try shortcuts.register(hotKey)
            hotKeyRegistered = true
        } catch {
            hotKeyError = error
        }
        refreshSystemState()
    }

    func setInterfaceLanguage(_ language: InterfaceLanguage) {
        interfaceLanguage = language
        defaults.set(language.rawValue, forKey: Key.language)
        refreshInterfaceLanguage()
    }

    func refreshInterfaceLanguage() {
        let updated = InterfaceStrings(language: interfaceLanguage)
        if updated != strings { strings = updated }
    }

    func refreshSystemState() {
        refreshInterfaceLanguage()
        accessibilityGranted = selection.isAccessibilityGranted
        if accessibilityGranted, case .permissionNeeded = status {
            status = nil
        }
        let loginStatus = login.status
        loginRequiresApproval = loginStatus == .requiresApproval
        launchAtLogin = loginStatus == .enabled || loginRequiresApproval
    }

    func refreshLayouts() {
        let updated = KeyboardLayoutCatalog()
        guard converter == nil || englishLayouts != updated.englishLayouts ||
                russianLayouts != updated.russianLayouts else { return }

        catalog = updated
        let pair = Self.preferredPair(in: updated, defaults: defaults)
        selectedEnglishLayoutID = pair.english
        selectedRussianLayoutID = pair.russian
        do {
            converter = try updated.makeConverter(englishID: pair.english, russianID: pair.russian)
            layoutError = nil
        } catch {
            converter = nil
            layoutError = error
        }
    }

    private static func preferredPair(
        in catalog: KeyboardLayoutCatalog, defaults: UserDefaults
    ) -> (english: String, russian: String) {
        func choose(_ layouts: [KeyboardLayoutDescriptor], key: String, preferred: [String]) -> String {
            let candidates = [defaults.string(forKey: key)].compactMap { $0 } + preferred
            return candidates.first { id in layouts.contains { $0.id == id } } ?? layouts[0].id
        }

        return (
            choose(catalog.englishLayouts, key: Key.english, preferred: [
                "com.apple.keylayout.ABC", "com.apple.keylayout.US", KeyboardLayoutCatalog.builtInEnglishID
            ]),
            choose(catalog.russianLayouts, key: Key.russian, preferred: [
                "com.apple.keylayout.RussianWin", "com.apple.keylayout.Russian", KeyboardLayoutCatalog.builtInRussianID
            ])
        )
    }

    func setEnglishLayout(_ id: String) {
        updateLayoutPair(english: id, russian: selectedRussianLayoutID)
    }

    func setRussianLayout(_ id: String) {
        updateLayoutPair(english: selectedEnglishLayoutID, russian: id)
    }

    private func updateLayoutPair(english: String, russian: String) {
        do {
            converter = try catalog.makeConverter(englishID: english, russianID: russian)
            selectedEnglishLayoutID = english
            selectedRussianLayoutID = russian
            defaults.set(english, forKey: Key.english)
            defaults.set(russian, forKey: Key.russian)
            layoutError = nil
        } catch {
            layoutError = error
        }
    }

    func setSwitchLayoutAfterConversion(_ enabled: Bool) {
        switchLayoutAfterConversion = enabled
        defaults.set(enabled, forKey: Key.switchInput)
    }

    func previewConversion(_ text: String) -> String {
        converter?.convert(text) ?? text
    }

    func setHotKey(_ configuration: HotKeyConfiguration) {
        do {
            try shortcuts.register(configuration)
            hotKey = configuration
            hotKeyRegistered = true
            hotKeyError = nil
            if let data = try? JSONEncoder().encode(configuration) {
                defaults.set(data, forKey: Key.hotKey)
            }
        } catch {
            hotKeyError = error
        }
    }

    func convertSelectedText() {
        guard !isConverting else { return }
        accessibilityGranted = selection.isAccessibilityGranted
        guard accessibilityGranted else {
            requestAccessibilityAccess()
            report(.permissionNeeded)
            return
        }
        guard let converter else {
            report(.failure(layoutError ?? KeyboardLayoutCatalogError.cannotBuildMapping))
            return
        }

        let targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let switchInput = switchLayoutAfterConversion
        let english = selectedEnglishLayoutID
        let russian = selectedRussianLayoutID
        isConverting = true
        status = nil
        Task { @MainActor in
            defer { isConverting = false }
            guard let targetPID, NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID else {
                report(.failure(SelectedTextError.focusChanged))
                return
            }
            do {
                let direction = try await selection.convertSelectedText(using: converter)
                guard switchInput, NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID else { return }
                let target = direction == .englishToRussian ? russian : english
                do {
                    try catalog.selectLayout(withID: target)
                } catch {
                    report(.corrected(error))
                }
            } catch {
                report(.failure(error))
            }
        }
    }

    private func report(_ status: ConversionStatus) {
        self.status = status
        NSSound.beep()
    }

    func requestAccessibilityAccess() {
        selection.requestAccessibilityAccess()
        refreshSystemState()
    }

    func openAccessibilitySettings() {
        selection.openAccessibilitySettings()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try login.setEnabled(enabled)
        } catch {
            alert = AppAlert(
                title: strings.text("Couldn’t change the login item"),
                message: strings.describe(error)
            )
        }
        refreshSystemState()
    }

    func openLoginItemsSettings() {
        login.openSystemSettings()
    }
}

private enum ConversionStatus {
    case permissionNeeded
    case failure(any Error)
    case corrected(any Error)

    func message(using strings: InterfaceStrings) -> String {
        switch self {
        case .permissionNeeded: SelectedTextError.accessibilityPermissionMissing.message(using: strings)
        case .failure(let error): strings.describe(error)
        case .corrected(let error): strings.format("Text corrected. %@", strings.describe(error))
        }
    }
}

struct AppAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}
