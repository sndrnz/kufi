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
        let buddies = model.buddies

        VStack(alignment: .leading, spacing: 14) {
            header

            if buddies.isEmpty {
                NoBuddiesCard { showSettings(on: .buddies) }
            } else {
                BuddyList(buddies: buddies)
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
        .animation(.snappy, value: buddies)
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
            // Only worth a mention when something's wrong.
            if case .retrying = model.client.state {
                StatusPill(state: model.client.state)
            }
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
                showSettings(on: .buddies)
            } label: {
                Image(systemName: "person.badge.plus")
            }
            .buttonStyle(IconButtonStyle())
            .help("Add a coffee buddy")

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

/// Shown when there's nobody to ask yet.
private struct NoBuddiesCard: View {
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
                    Text("No coffee buddies yet")
                        .font(.system(.headline, design: .rounded))
                    Text("Swap Kufi links with a colleague")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            Button("Add a Coffee Buddy…", action: onAdd)
                .buttonStyle(CapsuleButtonStyle(tint: .coffee))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 14, style: .continuous))
    }
}

/// Everyone you can ask, each with their own Ask button and waiting state.
private struct BuddyList: View {
    @Environment(CoffeeModel.self) private var model
    let buddies: [Buddy]

    var body: some View {
        VStack(spacing: 2) {
            ForEach(buddies) { buddy in
                BuddyPanelRow(
                    buddy: buddy,
                    pending: model.pending[buddy.id],
                    onAsk: { model.askForCoffee(buddy.id) },
                    onCancel: { model.cancelRequest(buddy.id) }
                )
            }
        }
        .padding(4)
        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 14, style: .continuous))
    }
}

private struct BuddyPanelRow: View {
    let buddy: Buddy
    let pending: CoffeeModel.PendingRequest?
    let onAsk: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                BuddyAvatar(buddy: buddy, size: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text(buddy.displayName)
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
                Text("Asked \(RequestPopup.age(of: pending.sentAt, now: context.date))")
            }
        } else {
            Text(buddy.statusLine)
        }
    }

    @ViewBuilder private var trailing: some View {
        if pending != nil {
            Button("Cancel", action: onCancel)
                .buttonStyle(CapsuleButtonStyle())
                .fixedSize()
        } else {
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
            .help("Ask \(buddy.displayName) for coffee")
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
