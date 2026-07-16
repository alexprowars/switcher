import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            header

            Divider()

            layoutSection

            VStack(alignment: .leading, spacing: 10) {
                Text("Сочетание клавиш")
                    .font(.headline)

                ShortcutRecorderView(
                    shortcut: model.hotKey,
                    onChange: model.setHotKey
                )
                .frame(height: 34)

                Text("Щёлкните по полю и нажмите новое сочетание. Нужен хотя бы один модификатор: ⌘, ⌥, ⌃ или ⇧.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let message = model.hotKeyErrorMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Toggle(
                "Запускать Switcher при входе в систему",
                isOn: Binding(
                    get: { model.launchAtLogin },
                    set: model.setLaunchAtLogin
                )
            )

            accessibilitySection
        }
        .padding(24)
        .frame(width: 520)
        .onAppear {
            model.refreshSystemState()
        }
        .alert(item: $model.alert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK"))
            )
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("Switcher")
                    .font(.title2.weight(.semibold))
                Text("Исправляет текст, набранный в неверной русской или английской раскладке.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var layoutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Раскладки")
                .font(.headline)

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    Text("Английская")
                    Picker(
                        "Английская раскладка",
                        selection: Binding(
                            get: { model.selectedEnglishLayoutID },
                            set: model.setEnglishLayout
                        )
                    ) {
                        ForEach(model.englishLayouts) { layout in
                            Text(layout.name).tag(layout.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity)
                }

                GridRow {
                    Text("Русская")
                    Picker(
                        "Русская раскладка",
                        selection: Binding(
                            get: { model.selectedRussianLayoutID },
                            set: model.setRussianLayout
                        )
                    ) {
                        ForEach(model.russianLayouts) { layout in
                            Text(layout.name).tag(layout.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity)
                }
            }

            Text("Switcher сопоставляет символы по физическим клавишам выбранной пары.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle(
                "Переключать раскладку при конвертации текста",
                isOn: Binding(
                    get: { model.switchLayoutAfterConversion },
                    set: model.setSwitchLayoutAfterConversion
                )
            )
            .toggleStyle(.checkbox)

            if let message = model.layoutErrorMessage {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var accessibilitySection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: model.accessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(model.accessibilityGranted ? .green : .orange)

                    Text(
                        model.accessibilityGranted
                            ? "Универсальный доступ разрешён"
                            : "Нужен доступ к выделенному тексту"
                    )
                    .font(.headline)
                }

                Text("macOS запрашивает это разрешение, чтобы Switcher мог прочитать и заменить выделение в активном приложении. Текст обрабатывается только на Mac и никуда не отправляется.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                if !model.accessibilityGranted {
                    HStack {
                        Button("Запросить разрешение") {
                            model.requestAccessibilityAccess()
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Открыть Системные настройки") {
                            model.openAccessibilitySettings()
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }
}
