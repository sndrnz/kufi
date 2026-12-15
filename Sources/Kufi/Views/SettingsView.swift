import AppKit
import KufiCore
import ServiceManagement
import SwiftUI

enum SettingsTab: Hashable {
    case general
    case pairing
    case about
}

/// The settings window: a standard macOS settings toolbar with one tab per pane.
struct SettingsView: View {
    @State private var selection: SettingsTab

    init(initialTab: SettingsTab = .general) {
        _selection = State(initialValue: initialTab)
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab("General", systemImage: "gearshape", value: .general) {
                GeneralSettingsPane()
            }
            Tab("Pairing", systemImage: "person.2", value: .pairing) {
                PairingSettingsPane()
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
                SettingsRow("Your name", subtitle: "Shown on your buddy's popup") {
                    InsetTextField(prompt: "Name", text: $settings.name)
                        .frame(width: 180)
                }
            }

            SettingsSection("Startup") {
                SettingsRow("Launch at login", subtitle: "So you never miss a coffee") {
                    Toggle("Launch at login", isOn: $launchAtLogin)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                        .tint(.coffee)
                        .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                } below: {
                    if let launchAtLoginError {
                        Text(launchAtLoginError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }

            SettingsSection("Popup") {
                SettingsRow("Test popup", subtitle: "See what your buddy sees") {
                    Button("Show") { model.showTestPopup() }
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

struct PairingSettingsPane: View {
    @Environment(CoffeeModel.self) private var model

    @State private var joinDraft = ""
    @State private var copied = false
    @State private var confirmNewLink = false

    private var joinChannel: Channel? { Channel(string: joinDraft) }
    private var canJoin: Bool { joinChannel != nil && joinChannel != model.settings.channel }

    var body: some View {
        let settings = model.settings

        SettingsPane {
            if settings.createdChannelOnLaunch {
                pairingHint
            }

            SettingsSection(
                "Coffee channel",
                footer: "Anyone who knows the invite link can send you coffee requests, so keep it between you."
            ) {
                SettingsRow("Your invite link", subtitle: "Send it to your coffee buddy") {
                    Button(action: copyInviteLink) {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .contentTransition(.symbolEffect(.replace))
                            .frame(minWidth: 64)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.coffee)
                    .disabled(settings.channel == nil)
                } below: {
                    Text(settings.channel?.inviteLink ?? "–")
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .insetField()
                }

                SettingsDivider()

                SettingsRow("Join a channel", subtitle: "Paste the invite link your buddy sent you") {
                    Button("Join", action: join)
                        .buttonStyle(.borderedProminent)
                        .tint(.coffee)
                        .disabled(!canJoin)
                } below: {
                    VStack(alignment: .leading, spacing: 6) {
                        InsetTextField(prompt: "https://ntfy.sh/kufi-…", text: $joinDraft, monospaced: true)
                            .onSubmit(join)
                        if !joinDraft.isEmpty && joinChannel == nil {
                            Label("That doesn't look like a Kufi invite link.", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else if let joinChannel, joinChannel.isGuessable {
                            Label("Short channel names are easy to guess.", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }

                SettingsDivider()

                SettingsRow("New invite link", subtitle: "Stops requests sent to the old link") {
                    Button("Generate…") { confirmNewLink = true }
                        .confirmationDialog("Generate a new invite link?", isPresented: $confirmNewLink) {
                            Button("Generate New Link", role: .destructive) {
                                settings.setChannel(Channel.generate())
                            }
                        } message: {
                            Text("Your coffee buddy will need the new link to reach you.")
                        }
                }
            }

            SettingsSection("Connection") {
                SettingsRow("Server", subtitle: settings.channel?.server.host() ?? "Not set up") {
                    StatusPill(state: model.client.state)
                }
            }
        }
    }

    private var pairingHint: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "person.2.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(LinearGradient.coffee, in: .circle)
            VStack(alignment: .leading, spacing: 3) {
                Text("Pair with your coffee buddy")
                    .font(.headline)
                Text("Copy your invite link and send it to them, or paste theirs under “Join a channel”. You both need to use the same link.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.coffee.opacity(0.14), in: .rect(cornerRadius: 12, style: .continuous))
    }

    private func copyInviteLink() {
        guard let link = model.settings.channel?.inviteLink else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
        withAnimation { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation { copied = false }
        }
    }

    private func join() {
        guard canJoin, let channel = joinChannel else { return }
        model.settings.setChannel(channel)
        joinDraft = ""
    }
}

struct AboutSettingsPane: View {
    @State private var copiedURL = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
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
                SettingsRow("Hotkey", subtitle: "Bind this URL to a shortcut in Raycast, Alfred or Shortcuts") {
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
        }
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
