import AppKit
import KufiCore
import SwiftUI

/// The icon in the menu bar: a cup (outlined while offline), an hourglass while waiting,
/// plus the number of missed coffees.
struct MenuBarIcon: View {
    let model: CoffeeModel

    var body: some View {
        let symbol = if !model.pending.isEmpty {
            "hourglass"
        } else if model.client.state == .connected {
            "cup.and.saucer.fill"
        } else {
            "cup.and.saucer"
        }
        if model.unseenMissed > 0 {
            HStack(spacing: 2) {
                Image(systemName: symbol)
                Text("\(model.unseenMissed)")
            }
        } else {
            Image(systemName: symbol)
        }
    }
}

/// The panel that opens from the menu bar icon.
struct MenuBarPanel: View {
    @Environment(CoffeeModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let contacts = model.contacts

        VStack(alignment: .leading, spacing: 14) {
            header

            if contacts.isEmpty {
                NoContactsCard { showSettings(on: .contacts) }
            } else if contacts.count == 1, let contact = contacts.first, contact.canAsk {
                // With one contact, keep the big button.
                if let pending = model.pending[contact.id] {
                    WaitingCard(name: contact.displayName, request: pending) { model.cancelRequest(contact.id) }
                        .transition(.blurReplace)
                } else {
                    AskButton(name: contact.displayName) { model.askForCoffee(contact.id) }
                        .transition(.blurReplace)
                }
            } else {
                ContactList(contacts: contacts)
            }

            if model.settings.isSnoozed, let until = model.settings.snoozedUntil {
                SnoozeBanner(until: until) { model.resume() }
            }

            if !model.activity.isEmpty {
                ActivityList(items: model.activity)
            }

            Divider()
            footer
        }
        .padding(14)
        .frame(width: 310)
        .animation(.snappy, value: model.pending)
        .animation(.snappy, value: contacts)
        .onAppear { model.markMissedSeen() }
    }

    private func showSettings(on tab: SettingsTab? = nil) {
        if let tab { model.settingsTab = tab }
        NSApp.activate()
        openSettings()
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 0) {
                Text("Kufi").font(.headline)
                Text(model.settings.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            StatusPill(state: model.client.state)
        }
    }

    private var footer: some View {
        HStack(spacing: 2) {
            if !model.settings.isSnoozed {
                Menu {
                    Button("30 Minutes") { model.snooze(for: 30 * 60) }
                    Button("1 Hour") { model.snooze(for: 60 * 60) }
                    Button("2 Hours") { model.snooze(for: 2 * 60 * 60) }
                    Divider()
                    Button("Rest of Today") { model.snoozeForRestOfDay() }
                } label: {
                    Label("Snooze", systemImage: "moon.zzz")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Pause popups, e.g. during meetings or screen sharing")
            }
            Spacer()
            Button {
                showSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(IconButtonStyle())
            .keyboardShortcut(",")
            .help("Settings")

            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(IconButtonStyle())
            .keyboardShortcut("q")
            .help("Quit Kufi")
        }
    }
}

private struct AskButton: View {
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "cup.and.heat.waves.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.18), in: .circle)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Ask for Coffee")
                        .font(.system(.headline, design: .rounded))
                    Text("Pops up on \(name)'s screen")
                        .font(.caption)
                        .opacity(0.85)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.right")
                    .font(.system(size: 13, weight: .bold))
                    .opacity(0.8)
            }
            .foregroundStyle(.white)
            .padding(12)
            .background(LinearGradient.coffee, in: .rect(cornerRadius: 14, style: .continuous))
            .shadow(color: Color.coffee.opacity(0.35), radius: 8, y: 3)
            .contentShape(.rect)
        }
        .buttonStyle(HoverPressStyle())
        .keyboardShortcut(.defaultAction)
    }
}

private struct WaitingCard: View {
    let name: String
    let request: CoffeeModel.PendingRequest
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "hourglass")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.coffee)
                    .symbolEffect(.rotate, options: .repeat(.periodic(delay: 1)))
                    .frame(width: 40, height: 40)
                    .background(Color.coffee.opacity(0.15), in: .circle)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Waiting for \(name)…")
                        .font(.system(.headline, design: .rounded))
                    TimelineView(.periodic(from: .now, by: 15)) { context in
                        Text("Asked \(RequestPopup.age(of: request.sentAt, now: context.date))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                CountdownBar(start: request.sentAt, end: request.expiresAt)
                Button("Cancel", action: onCancel)
                    .buttonStyle(CapsuleButtonStyle())
                    .fixedSize()
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 14, style: .continuous))
    }
}

/// Shown when there's nobody to ask yet.
private struct NoContactsCard: View {
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.coffee)
                    .frame(width: 40, height: 40)
                    .background(Color.coffee.opacity(0.15), in: .circle)
                VStack(alignment: .leading, spacing: 1) {
                    Text("No contacts yet")
                        .font(.system(.headline, design: .rounded))
                    Text("Add someone to ask them for coffee")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            Button("Add a Contact…", action: onAdd)
                .buttonStyle(CapsuleButtonStyle(tint: .coffee))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 14, style: .continuous))
    }
}

/// Everyone you can ask, each with their own Ask button and waiting state.
private struct ContactList: View {
    @Environment(CoffeeModel.self) private var model
    let contacts: [Contact]

    var body: some View {
        VStack(spacing: 2) {
            ForEach(contacts) { contact in
                ContactPanelRow(
                    contact: contact,
                    pending: model.pending[contact.id],
                    onAsk: { model.askForCoffee(contact.id) },
                    onCancel: { model.cancelRequest(contact.id) }
                )
            }
        }
        .padding(4)
        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 14, style: .continuous))
    }
}

private struct ContactPanelRow: View {
    let contact: Contact
    let pending: CoffeeModel.PendingRequest?
    let onAsk: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ContactAvatar(contact: contact, size: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text(contact.status == .invited && contact.name.isEmpty ? "New invite" : contact.displayName)
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .lineLimit(1)
                    subtitle
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                trailing
            }
            if let pending {
                CountdownBar(start: pending.sentAt, end: pending.expiresAt)
                    .padding(.leading, 40)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
    }

    @ViewBuilder private var subtitle: some View {
        if let pending {
            TimelineView(.periodic(from: .now, by: 15)) { context in
                Text("Waiting · asked \(RequestPopup.age(of: pending.sentAt, now: context.date))")
            }
        } else {
            switch contact.status {
            case .invited: Text("Waiting to connect")
            case .removedByPeer: Text("Removed you")
            case .connected:
                if let last = contact.lastCoffeeAt {
                    Text("Last coffee \(last.formatted(.relative(presentation: .named)))")
                } else {
                    Text("Connected")
                }
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        if pending != nil {
            Button("Cancel", action: onCancel)
                .buttonStyle(CapsuleButtonStyle())
                .fixedSize()
        } else if contact.canAsk {
            Button(action: onAsk) {
                Label("Ask", systemImage: "cup.and.heat.waves.fill")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(LinearGradient.coffee, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(HoverPressStyle(cornerRadius: 20))
            .fixedSize()
            .help("Ask \(contact.displayName) for coffee")
        }
    }
}

private struct SnoozeBanner: View {
    let until: Date
    let onResume: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "moon.zzz.fill")
                .foregroundStyle(.indigo)
            VStack(alignment: .leading, spacing: 0) {
                Text("Snoozed until \(until.formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline.weight(.semibold))
                Text("Coffee requests are declined")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Resume", action: onResume)
                .buttonStyle(CapsuleButtonStyle(tint: .indigo))
                .fixedSize()
        }
        .padding(10)
        .background(Color.indigo.opacity(0.12), in: .rect(cornerRadius: 12, style: .continuous))
    }
}

private struct ActivityList: View {
    let items: [CoffeeModel.Activity]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(items) { item in
                HStack(spacing: 8) {
                    BadgeView(badge: item.badge, size: 20)
                    Text(item.text)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Text(item.date, format: .dateTime.hour().minute())
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }
        }
    }
}
