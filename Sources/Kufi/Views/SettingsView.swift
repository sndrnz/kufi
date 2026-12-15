import AppKit
import KufiCore
import ServiceManagement
import SwiftUI

enum SettingsTab: Hashable {
    case general
    case contacts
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
            Tab("Contacts", systemImage: "person.2", value: .contacts) {
                ContactsSettingsPane()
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
                SettingsRow("Your name", subtitle: "Shown on your contacts' popups") {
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
                SettingsRow("Test popup", subtitle: "See what your contacts see") {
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

struct ContactsSettingsPane: View {
    @Environment(CoffeeModel.self) private var model

    @State private var joinDraft = ""
    @State private var joinError: String?
    @State private var copiedContactID: Contact.ID?

    private var joinChannel: Channel? { Channel(string: joinDraft) }

    var body: some View {
        let contacts = model.contacts

        SettingsPane {
            if contacts.isEmpty {
                emptyHint
            }

            SettingsSection(
                "Contacts",
                footer: "Each contact has their own private link. Anyone who knows it can send you coffee requests, so only share it with that person."
            ) {
                if contacts.isEmpty {
                    SettingsRow("No contacts yet", subtitle: "Invite someone or join their link below") {
                        EmptyView()
                    }
                } else {
                    ForEach(Array(contacts.enumerated()), id: \.element.id) { index, contact in
                        if index > 0 { SettingsDivider() }
                        ContactSettingsRow(
                            contact: contact,
                            copied: copiedContactID == contact.id,
                            onCopy: { copyLink(of: contact) },
                            onRemove: { model.removeContact(contact.id) }
                        )
                    }
                }
            }

            SettingsSection("Add a contact") {
                SettingsRow("Invite someone", subtitle: "Creates a private link and copies it") {
                    Button("Create Link") { copyLink(of: model.createInvite()) }
                        .buttonStyle(.borderedProminent)
                        .tint(.coffee)
                }

                SettingsDivider()

                SettingsRow("Join with a link", subtitle: "Paste the link someone sent you") {
                    Button("Join", action: join)
                        .buttonStyle(.borderedProminent)
                        .tint(.coffee)
                        .disabled(joinChannel == nil)
                } below: {
                    VStack(alignment: .leading, spacing: 6) {
                        InsetTextField(prompt: "https://ntfy.sh/kufi-…", text: $joinDraft, monospaced: true)
                            .onSubmit(join)
                            .onChange(of: joinDraft) { joinError = nil }
                        if let joinError {
                            Label(joinError, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else if !joinDraft.isEmpty && joinChannel == nil {
                            Label("That doesn't look like a Kufi link.", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else if let joinChannel, joinChannel.isGuessable {
                            Label("Short channel names are easy to guess.", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }

            SettingsSection("Connection") {
                SettingsRow("Server", subtitle: servers) {
                    StatusPill(state: model.client.state)
                }
            }
        }
    }

    private var servers: String {
        let hosts = model.contacts.compactMap { $0.channel.server.host() }
        let unique = hosts.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return unique.isEmpty ? "Connects once you add a contact" : unique.joined(separator: ", ")
    }

    private var emptyHint: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "person.2.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(LinearGradient.coffee, in: .circle)
            VStack(alignment: .leading, spacing: 3) {
                Text("Add your first coffee buddy")
                    .font(.headline)
                Text("Click “Create Link” and send the link to them, or paste a link someone sent you under “Join with a link”.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.coffee.opacity(0.14), in: .rect(cornerRadius: 12, style: .continuous))
    }

    private func copyLink(of contact: Contact) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(contact.channel.inviteLink, forType: .string)
        withAnimation { copiedContactID = contact.id }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation { if copiedContactID == contact.id { copiedContactID = nil } }
        }
    }

    private func join() {
        guard let channel = joinChannel else { return }
        do {
            try model.join(channel)
            joinDraft = ""
        } catch {
            joinError = error.localizedDescription
        }
    }
}

/// One contact in the settings: who, since when, and actions.
private struct ContactSettingsRow: View {
    let contact: Contact
    let copied: Bool
    let onCopy: () -> Void
    let onRemove: () -> Void

    @State private var confirmRemove = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ContactAvatar(contact: contact, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(contact.status == .removedByPeer ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
                Spacer(minLength: 12)
                trailing
            }
            if contact.status == .invited {
                Text(contact.channel.inviteLink)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .insetField()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .confirmationDialog("Remove \(title)?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive, action: onRemove)
        } message: {
            Text(contact.status == .removedByPeer
                 ? "They already removed you."
                 : "Neither of you can send coffee requests on this link anymore.")
        }
    }

    private var title: String {
        contact.status == .invited && contact.name.isEmpty ? "New invite" : contact.displayName
    }

    private var subtitle: String {
        switch contact.status {
        case .invited:
            "Waiting to connect · send them the link"
        case .removedByPeer:
            "Removed you as a contact"
        case .connected:
            if let last = contact.lastCoffeeAt {
                "Last coffee \(last.formatted(.relative(presentation: .named)))"
            } else {
                "Connected since \(contact.addedAt.formatted(.dateTime.day().month()))"
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        switch contact.status {
        case .invited:
            HStack(spacing: 6) {
                Button(action: onCopy) {
                    Label(copied ? "Copied" : "Copy Link", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                }
                removeMenu
            }
        case .connected:
            removeMenu
        case .removedByPeer:
            Button("Remove") { onRemove() }
        }
    }

    private var removeMenu: some View {
        Menu {
            Button("Copy Link", systemImage: "doc.on.doc", action: onCopy)
            Divider()
            Button("Remove…", systemImage: "person.badge.minus", role: .destructive) { confirmRemove = true }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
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
