import KufiCore
import SwiftUI

/// Settings → Appearance: everything that only changes how Kufi looks, moves and sounds
/// on this Mac. Nothing here affects what buddies see.
struct AppearanceSettingsPane: View {
    @Environment(CoffeeModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings

        SettingsPane {
            SettingsSection("Color", footer: "Choose a color for each buddy under Coffee Buddies.") {
                SettingsRow("Accent color") {
                    AccentPicker(selection: $settings.accentTheme)
                }
                SettingsDivider()
                SettingsRow("Popups in buddy colors", subtitle: "Otherwise they use the accent color") {
                    SettingsSwitch("Popups in buddy colors", isOn: $settings.buddyColorPopups)
                }
            }

            SettingsSection("Menu bar icon") {
                SettingsRow("Icon") {
                    Picker("Icon", selection: $settings.menuBarSymbol) {
                        ForEach(MenuBarSymbol.allCases, id: \.self) { option in
                            Image(systemName: option.symbol(connected: true))
                                .accessibilityLabel(option.name)
                                .tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .accentTint()
                }
                SettingsDivider()
                SettingsRow("Countdown icon", subtitle: "After “In 5 min”") {
                    Picker("Countdown icon", selection: $settings.countdownSymbol) {
                        ForEach(CountdownSymbol.allCases, id: \.self) { option in
                            if let symbol = option.symbol {
                                Image(systemName: symbol)
                                    .accessibilityLabel(option.name)
                                    .tag(option)
                            } else {
                                Text(option.name).tag(option)
                            }
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .accentTint()
                }
                SettingsDivider()
                SettingsRow("Time left") {
                    Picker("Time left", selection: $settings.countdownFormat) {
                        ForEach(CountdownFormat.allCases, id: \.self) { option in
                            Text(option.example).tag(option)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            SettingsSection("Popup", footer: easyToMiss ? "Without shake and sound, coffee requests are easy to miss." : nil) {
                SettingsRow("Position") {
                    Picker("Position", selection: $settings.popupPosition) {
                        ForEach(PopupPosition.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                SettingsDivider()
                SettingsRow("Screen") {
                    Picker("Screen", selection: $settings.popupScreen) {
                        ForEach(PopupScreen.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                SettingsDivider()
                SettingsRow("Shake") {
                    Picker("Shake", selection: $settings.shakeStyle) {
                        ForEach(ShakeStyle.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                SettingsDivider()
                SettingsRow("Request sound") {
                    Picker("Request sound", selection: $settings.requestSound) {
                        Text(PopupSound.none.name).tag(PopupSound.none)
                        Divider()
                        ForEach(PopupSound.allCases.filter { $0 != .none }, id: \.self) { Text($0.name).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: settings.requestSound) { _, sound in sound.play() }
                }
                SettingsDivider()
                SettingsRow("Repeat sound", subtitle: "Every minute until you answer") {
                    SettingsSwitch("Repeat sound", isOn: $settings.repeatRequestSound)
                        .disabled(settings.requestSound == .none)
                }
                SettingsDivider()
                SettingsRow("Answer sounds", subtitle: "When someone answers and when it's time for coffee") {
                    SettingsSwitch("Answer sounds", isOn: $settings.playAnswerSounds)
                }
                SettingsDivider()
                SettingsRow("Test popup", subtitle: "See what a coffee request looks like") {
                    Button("Show") { model.showTestPopup() }
                }
            }
        }
    }

    private var easyToMiss: Bool {
        model.settings.shakeStyle == .off && model.settings.requestSound == .none
    }
}

private extension CountdownFormat {
    /// Shown in the picker instead of a name.
    var example: String {
        switch self {
        case .hybrid: "4m, then 40s"
        case .minutes: "4m"
        case .seconds: "04:40"
        }
    }
}

private extension PopupScreen {
    var name: String {
        switch self {
        case .pointer: "With the pointer"
        case .main: "Main display"
        }
    }
}

/// A row of color circles, with a ring around the selected one.
private struct AccentPicker: View {
    @Binding var selection: AccentTheme

    var body: some View {
        HStack(spacing: 8) {
            ForEach(AccentTheme.allCases, id: \.self) { theme in
                ColorSwatch(theme: theme, name: theme.name, isSelected: theme == selection) {
                    selection = theme
                }
            }
        }
    }
}

/// The same colors for one buddy, after a first circle for "whatever the accent color is".
struct BuddyColorPicker: View {
    @Binding var selection: AccentTheme?
    @Environment(\.accentTheme) private var accentTheme

    var body: some View {
        HStack(spacing: 8) {
            ColorSwatch(theme: accentTheme, name: "Accent color", symbol: "paintpalette.fill",
                        isSelected: selection == nil) {
                selection = nil
            }
            Divider().frame(height: 18)
            ForEach(AccentTheme.allCases, id: \.self) { theme in
                ColorSwatch(theme: theme, name: theme.name, isSelected: theme == selection) {
                    selection = theme
                }
            }
        }
    }
}

/// A color circle to click, with a ring around it while it's selected.
private struct ColorSwatch: View {
    let theme: AccentTheme
    let name: String
    var symbol: String?
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            Circle()
                .fill(.accentGradient)
                .environment(\.accentTheme, theme)
                .frame(width: 20, height: 20)
                .overlay {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .padding(3)
                .overlay {
                    Circle().strokeBorder(theme.base, lineWidth: 2)
                        .opacity(isSelected ? 1 : 0)
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
