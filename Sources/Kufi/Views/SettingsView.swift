import AppKit
import KufiCore
import ServiceManagement
import SwiftUI

enum SettingsTab: Hashable {
    case general
    case appearance
    case buddies
    case whatsNew
    case about
}

/// The settings window: a standard macOS settings toolbar with one tab per pane.
struct SettingsView: View {
    @Environment(CoffeeModel.self) private var model

    var body: some View {
        @Bindable var model = model

        TabView(selection: $model.settingsTab) {
            Tab("General", systemImage: "gearshape", value: .general) {
                GeneralSettingsPane()
            }
            Tab("Appearance", systemImage: "paintpalette", value: .appearance) {
                AppearanceSettingsPane()
            }
            Tab("Coffee Buddies", systemImage: "person.2", value: .buddies) {
                BuddiesSettingsPane()
            }
            Tab("What's New", systemImage: "sparkles", value: .whatsNew) {
                WhatsNewSettingsPane()
            }
            Tab("About", systemImage: "info.circle", value: .about) {
                AboutSettingsPane()
            }
        }
        .onAppear {
            // Kufi is a menu bar app, so it has to activate itself to take keyboard input.
            NSApp.activate()
            // Don't start with a text field focused and its text selected.
            DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
    }
}

// MARK: - Panes

struct GeneralSettingsPane: View {
    @Environment(CoffeeModel.self) private var model
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchAtLoginError: String?

    var body: some View {
        @Bindable var settings = model.settings

        SettingsPane {
            SettingsSection("Profile") {
                SettingsRow("Your name", subtitle: "Shown on your coffee buddies' popups") {
                    InsetTextField(prompt: "Name", text: $settings.name)
                        .frame(width: 180)
                }
            }

            QuietHoursSection()

            SettingsSection("Startup") {
                SettingsRow("Launch at login", subtitle: "So you never miss a coffee") {
                    SettingsSwitch("Launch at login", isOn: $launchAtLogin)
                        .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                } below: {
                    if let launchAtLoginError {
                        Text(launchAtLoginError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }

            SettingsSection("Menu bar") {
                SettingsRow("Recent activity", subtitle: "How many of the latest events the panel shows") {
                    Picker("Recent activity", selection: $settings.recentCount) {
                        ForEach(AppSettings.recentCountOptions, id: \.self) { count in
                            Text(count == 0 ? "None" : "\(count)").tag(count)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = "Couldn't change the login item (\(error.localizedDescription)). Is Kufi running from Kufi.app?"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct BuddiesSettingsPane: View {
    @Environment(CoffeeModel.self) private var model

    @State private var addDraft = ""
    @State private var addError: String?
    @State private var isAdding = false
    @State private var copied = false

    var body: some View {
        let buddies = model.buddies

        SettingsPane {
            SettingsSection(
                "Your Kufi link",
                footer: "Give it to anyone you'd like to have coffee with. They paste it into their Kufi."
            ) {
                SettingsBlock {
                    HStack(spacing: 10) {
                        Text(model.settings.buddyLink.link)
                            .font(.system(.callout, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .insetField()
                        Button(action: copyLink) {
                            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                                .contentTransition(.symbolEffect(.replace))
                                .frame(minWidth: 64)
                        }
                        .buttonStyle(.borderedProminent)
                        .accentTint()
                    }
                }
            }

            SettingsSection("Add a coffee buddy") {
                SettingsBlock {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            InsetTextField(prompt: "Paste their Kufi link", text: $addDraft, monospaced: true)
                                .onSubmit(add)
                                .onChange(of: addDraft) { addError = nil }
                            Button(action: add) {
                                Text("Add").frame(minWidth: 64)
                            }
                            .buttonStyle(.borderedProminent)
                            .accentTint()
                            .disabled(addDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAdding)
                        }
                        if let addError {
                            Label(addError, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            SettingsSection("Your coffee buddies") {
                if buddies.isEmpty {
                    SettingsRow("No coffee buddies yet", subtitle: "Paste someone's link above, or send them yours") {
                        EmptyView()
                    }
                } else {
                    ForEach(Array(buddies.enumerated()), id: \.element.id) { index, buddy in
                        if index > 0 { SettingsDivider() }
                        BuddySettingsRow(buddy: buddy,
                                         theme: theme(of: buddy.id),
                                         onShowHistory: { model.historyBuddyID = buddy.id },
                                         onRemove: { model.removeBuddy(buddy.id) })
                    }
                }
            }
        }
        .sheet(isPresented: showsHistory) {
            if let buddy = model.historyBuddyID.flatMap(model.settings.buddy) {
                BuddyHistoryView(buddy: buddy)
            }
        }
    }

    /// Open while there's a buddy to show; closes by itself if they're removed meanwhile.
    private var showsHistory: Binding<Bool> {
        Binding {
            model.historyBuddyID.flatMap(model.settings.buddy) != nil
        } set: { shown in
            if !shown { model.historyBuddyID = nil }
        }
    }

    private func theme(of id: Buddy.ID) -> Binding<AccentTheme?> {
        Binding {
            model.settings.buddy(id)?.theme
        } set: { theme in
            model.settings.updateBuddy(id) { $0.theme = theme }
        }
    }

    private func copyLink() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(model.settings.buddyLink.link, forType: .string)
        withAnimation { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation { copied = false }
        }
    }

    private func add() {
        let text = addDraft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !isAdding else { return }
        isAdding = true
        Task {
            defer { isAdding = false }
            do {
                try await model.addBuddy(link: text)
                addDraft = ""
            } catch {
                addError = error.localizedDescription
            }
        }
    }
}

/// One buddy in the settings: who, since when, their options and history, and Remove.
private struct BuddySettingsRow: View {
    let buddy: Buddy
    @Binding var theme: AccentTheme?
    let onShowHistory: () -> Void
    let onRemove: () -> Void

    @State private var showsOptions = false
    @State private var confirmRemove = false

    var body: some View {
        HStack(spacing: 10) {
            BuddyAvatar(buddy: buddy, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(buddy.displayName)
                Text(buddy.statusLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Button { showsOptions = true } label: {
                Image(systemName: "paintpalette")
            }
            .help("Choose a color for \(buddy.displayName)")
            .accessibilityLabel("Color of \(buddy.displayName)")
            .popover(isPresented: $showsOptions, arrowEdge: .bottom) {
                BuddyOptionsView(theme: $theme)
            }
            Button("History", action: onShowHistory)
            Button("Remove") { confirmRemove = true }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .confirmationDialog("Remove \(buddy.displayName)?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive, action: onRemove)
        } message: {
            Text("You'll disappear from their Kufi too. You can add each other again any time.")
        }
    }
}

/// What you can change about a single buddy, in a popover. Only on this Mac.
struct BuddyOptionsView: View {
    @Binding var theme: AccentTheme?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Color")
                Text(theme?.name ?? "Same as the accent color")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            BuddyColorPicker(selection: $theme)
        }
        .padding(14)
    }
}

struct AboutSettingsPane: View {
    @Environment(CoffeeModel.self) private var model
    @State private var copiedURL = false

    private var version: String { Bundle.main.shortVersion }

    var body: some View {
        @Bindable var settings = model.settings

        SettingsPane {
            VStack(spacing: 4) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 96, height: 96)
                Text("Kufi")
                    .font(.system(.title, design: .rounded, weight: .bold))
                Text("Coffee requests that can't be missed")
                    .foregroundStyle(.secondary)
                Text("Version \(version)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)

            SettingsSection("How it works") {
                SettingsRow("Delivered by ntfy", subtitle: "Free, open-source push notifications over HTTP") {
                    Link("ntfy.sh", destination: URL(string: "https://ntfy.sh")!)
                }
                SettingsDivider()
                SettingsRow("Hotkey", subtitle: "Bind \(Bundle.main.coffeeURL)?to=Name to a shortcut in Raycast, Alfred or Shortcuts") {
                    Button(copiedURL ? "Copied" : "Copy \(Bundle.main.coffeeURL)") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(Bundle.main.coffeeURL, forType: .string)
                        copiedURL = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copiedURL = false
                        }
                    }
                }
            }

            SettingsSection("Updates") {
                CheckForUpdatesRow()
                SettingsDivider()
                SettingsRow("Check automatically", subtitle: "Asks GitHub once a day for a newer version") {
                    SettingsSwitch("Check automatically", isOn: $settings.checkForUpdates)
                }
            }
        }
    }
}

/// Check for a newer version right now, and what the last check found.
private struct CheckForUpdatesRow: View {
    @Environment(CoffeeModel.self) private var model

    var body: some View {
        let updates = model.updates
        let isChecking = updates.manualCheck == .checking

        SettingsRow("Check for updates", subtitle: subtitle) {
            HStack(spacing: 8) {
                if isChecking {
                    ProgressView().controlSize(.small)
                }
                Button("Check Now") { updates.checkNow() }
                    .disabled(isChecking || !updates.canCheck)
                if model.availableUpdate != nil {
                    Button("Show Update") { model.settingsTab = .whatsNew }
                        .buttonStyle(.borderedProminent)
                        .accentTint()
                        .help("See what's new and how to update")
                }
            }
        } below: {
            if updates.manualCheck == .failed {
                Label("Couldn't check for updates, try again later", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var subtitle: String {
        let updates = model.updates
        if !updates.canCheck { return "Not available in development builds" }
        if updates.manualCheck == .checking { return "Checking…" }
        if let update = model.availableUpdate { return "Kufi \(update.version) is available" }
        return updates.latest == nil ? "Not checked yet" : "You have the latest version"
    }
}

// MARK: - Building blocks

/// Common padding and width for a settings tab.
struct SettingsPane<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            content
        }
        .padding(20)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A titled group of rows on a softly filled card, with optional help text below.
struct SettingsSection<Content: View>: View {
    let title: String
    var footer: String?
    @ViewBuilder var content: Content

    init(_ title: String, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .padding(.leading, 4)
            VStack(spacing: 0) {
                content
            }
            .background(Color.settingsCard, in: .rect(cornerRadius: 12, style: .continuous))
            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

/// Label (and optional description) on the left, controls on the right, and an optional
/// full-width element underneath.
struct SettingsRow<Trailing: View, Below: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var below: Below

    init(_ title: String, subtitle: String? = nil,
         @ViewBuilder trailing: () -> Trailing,
         @ViewBuilder below: () -> Below) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
        self.below = below()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 12)
                trailing
            }
            below
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}

extension SettingsRow where Below == EmptyView {
    init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.init(title, subtitle: subtitle, trailing: trailing) { EmptyView() }
    }
}

/// A small switch in the accent color, for a row that already has a label.
struct SettingsSwitch: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Toggle(title, isOn: $isOn)
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
            .accentTint()
    }
}

/// A card row without a label, for a single full-width control.
struct SettingsBlock<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SettingsDivider: View {
    var body: some View {
        Divider().padding(.leading, 14)
    }
}

/// Text field drawn as a soft inset well, matching the cards (no bezel or focus ring).
struct InsetTextField: View {
    let prompt: String
    @Binding var text: String
    var monospaced = false

    var body: some View {
        let font: Font = monospaced ? .system(.callout, design: .monospaced) : .body
        TextField(prompt, text: $text, prompt: Text(""))
            .textFieldStyle(.plain)
            .labelsHidden()
            .font(font)
            // The text cursor and selection.
            .accentTint()
            // Our own placeholder, so it's reliably dimmed.
            .background(alignment: .leading) {
                if text.isEmpty {
                    Text(prompt)
                        .font(font)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }
            }
            .insetField()
    }
}

extension Color {
    /// A soft fill that sets the cards apart from the window: light gray on the white
    /// macOS 26 window in light mode, a subtle lift in dark mode.
    static let settingsCard = Color.primary.opacity(0.045)
}

extension View {
    func insetField() -> some View {
        padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 7, style: .continuous))
    }
}
