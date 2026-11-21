import SwiftUI

struct SettingsView: View {
    private enum Tab { case general, layouts }

    @Environment(AppModel.self) private var model
    private var tab = State(initialValue: Tab.general)
    private var example = State(initialValue: "Ghbdtn!")

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            Picker(model.strings.text("Settings section"), selection: tab.projectedValue) {
                Text(model.strings.text("General")).tag(Tab.general)
                Text(model.strings.text("Layouts")).tag(Tab.layouts)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 244)
            .padding(.top, 12)
            .padding(.bottom, 10)

            Divider()

            switch tab.wrappedValue {
            case .general: generalTab
            case .layouts: layoutsTab
            }
        }
        .frame(minWidth: 480, idealWidth: 540, maxWidth: 760,
               minHeight: 350, idealHeight: 440, maxHeight: 720)
        .navigationTitle(model.strings.text("Settings"))
        .onAppear { model.refreshSystemState() }
        .alert(item: $model.alert) { alert in
            Alert(title: Text(alert.title), message: Text(alert.message),
                  dismissButton: .default(Text(model.strings.text("Close"))))
        }
    }

    private var generalTab: some View {
        Form {
            Section {
                Picker(model.strings.text("Interface language"), selection: Binding(
                    get: { model.interfaceLanguage },
                    set: model.setInterfaceLanguage
                )) {
                    Text(model.strings.text("System Default")).tag(InterfaceLanguage.system)
                    Text(verbatim: "English").tag(InterfaceLanguage.en)
                    Text(verbatim: "Русский").tag(InterfaceLanguage.ru)
                }

                Toggle(model.strings.text("Open Switcher at login"), isOn: Binding(
                    get: { model.launchAtLogin },
                    set: model.setLaunchAtLogin
                ))

                if model.loginRequiresApproval {
                    Button(model.strings.text("Approve in Login Items…"), action: model.openLoginItemsSettings)
                }
            }

            Section {
                LabeledContent(model.strings.text("Keyboard shortcut")) {
                    ShortcutRecorderView(shortcut: model.hotKey, strings: model.strings, onChange: model.setHotKey)
                        .frame(width: 182, height: 30)
                }

                if let error = model.hotKeyErrorMessage {
                    feedback(error)
                }
            } header: {
                Text(model.strings.text("Selection correction"))
            } footer: {
                Text(model.strings.text("Select text in an app and press this shortcut to correct it. Click the shortcut to change it."))
            }

            Section(model.strings.text("Accessibility")) {
                LabeledContent(model.strings.text("Replace text in other apps")) {
                    if model.accessibilityGranted {
                        Label(model.strings.text("Allowed"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                    } else {
                        Label(model.strings.text("Access required"), systemImage: "lock")
                            .foregroundStyle(.secondary)
                    }
                }

                if !model.accessibilityGranted {
                    HStack {
                        Button(model.strings.text("Request Access"), action: model.requestAccessibilityAccess)
                            .buttonStyle(.borderedProminent)
                        Button(model.strings.text("Open System Settings…"), action: model.openAccessibilitySettings)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var layoutsTab: some View {
        Form {
            Section(model.strings.text("Keyboard layouts")) {
                Picker(model.strings.text("English layout"), selection: Binding(
                    get: { model.selectedEnglishLayoutID },
                    set: model.setEnglishLayout
                )) {
                    ForEach(model.englishLayouts) { layout in
                        Text(layout.displayName(using: model.strings)).tag(layout.id)
                    }
                }

                Picker(model.strings.text("Russian layout"), selection: Binding(
                    get: { model.selectedRussianLayoutID },
                    set: model.setRussianLayout
                )) {
                    ForEach(model.russianLayouts) { layout in
                        Text(layout.displayName(using: model.strings)).tag(layout.id)
                    }
                }

                Toggle(model.strings.text("Switch input source after correction"), isOn: Binding(
                    get: { model.switchLayoutAfterConversion },
                    set: model.setSwitchLayoutAfterConversion
                ))

                if let error = model.layoutErrorMessage {
                    feedback(error)
                }
            }

            Section {
                TextField(model.strings.text("Sample text"), text: example.projectedValue, prompt: Text(model.strings.text("Enter text")), axis: .vertical)
                    .lineLimit(1...3)
                    .autocorrectionDisabled()

                LabeledContent(model.strings.text("Result")) {
                    if example.wrappedValue.isEmpty {
                        Text("—").foregroundStyle(.secondary)
                    } else {
                        Text(verbatim: model.previewConversion(example.wrappedValue))
                            .textSelection(.enabled)
                    }
                }
            } header: {
                Text(model.strings.text("Preview"))
            } footer: {
                Text(model.strings.text("Enter text to try the selected layouts. The preview works without Accessibility access."))
            }
        }
        .formStyle(.grouped)
    }

    private func feedback(_ message: String) -> some View {
        Label {
            Text(message)
        } icon: {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
        }
        .font(.callout)
    }
}
