import AppKit
import KufiCore
import SwiftUI

/// The icon in the menu bar: a cup (outlined while offline), an hourglass while waiting,
/// a timer with the time left while counting down to a coffee. Otherwise the number of
/// missed coffees is next to it; never both, as the two numbers would be hard to tell apart.
struct MenuBarIcon: View {
    let model: CoffeeModel

    var body: some View {
        let settings = model.settings
        if !model.pending.isEmpty {
            label("hourglass")
        } else if let countdown = model.countdownText {
            Image(nsImage: .countdown(countdown, symbol: settings.countdownSymbol.symbol))
        } else {
            label(settings.menuBarSymbol.symbol(connected: model.client.state == .connected))
        }
    }

    @ViewBuilder private func label(_ symbol: String) -> some View {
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

private extension NSImage {
    /// The countdown drawn as one image: the menu bar ignores the font of a `Text`, so with
    /// its proportional digits the items next to it would move every second.
    static func countdown(_ text: String, symbol: String?) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let string = NSAttributedString(string: text, attributes: [.font: font])
        let icon = symbol.flatMap {
            NSImage(systemSymbolName: $0, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: NSFont.systemFontSize, weight: .regular))
        }
        let textX = icon.map { $0.size.width + 4 } ?? 0
        let height: CGFloat = 18
        let size = NSSize(width: (textX + string.size().width).rounded(.up), height: height)

        let image = NSImage(size: size, flipped: false) { _ in
            if let icon {
                icon.draw(in: NSRect(origin: NSPoint(x: 0, y: (height - icon.size.height) / 2), size: icon.size))
            }
            // Centers the digits, not the line, which also has room for descenders.
            let baseline = (height - font.capHeight) / 2
            string.draw(at: NSPoint(x: textX, y: baseline + font.descender))
            return true
        }
        // Follows the menu bar's light or dark look.
        image.isTemplate = true
        image.accessibilityDescription = "Coffee in \(text)"
        return image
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
                BuddyList(buddies: buddies) { buddy in
                    model.historyBuddyID = buddy.id
                    showSettings(on: .buddies)
                }
            }

            if let silence = model.silence {
                SnoozeBanner(silence: silence) { model.resume() }
            }

            // One hint at a time; after updating, the What's New one comes next.
            if let update = model.updateHint {
                UpdateBanner(version: update.version,
                             onShowNotes: { showSettings(on: .whatsNew) },
                             onDismiss: { model.dismissUpdateHint() })
            } else if model.unseenReleaseNotes, let version = model.version {
                WhatsNewBanner(version: version,
                               onShow: { showSettings(on: .whatsNew) },
                               onDismiss: { model.markReleaseNotesSeen() })
            }

            let recent = model.recentActivity
            if !recent.isEmpty {
                ActivityList(items: recent)
            }

            Divider()
            footer
        }
        .padding(14)
        .frame(width: 310)
        .animation(.snappy, value: model.pending)
        .animation(.snappy, value: model.meetups)
        .animation(.snappy, value: buddies)
        .animation(.snappy, value: model.silence)
        .animation(.snappy, value: model.unseenReleaseNotes)
        .animation(.snappy, value: model.updateHint?.version)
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
            if model.silence == nil {
                Menu {
                    if model.isQuietPeriodSkipped {
                        Button("Back to Quiet Hours") { model.returnToQuietHours() }
                        Divider()
                    }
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
                // Solid gradient with a white symbol, like the avatars: dark brown on a
                // faint brown tint disappears in dark mode.
                Image(systemName: "person.2.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(.accentGradient, in: .circle)
                VStack(alignment: .leading, spacing: 1) {
                    Text("No coffee buddies yet")
                        .font(.system(.headline, design: .rounded))
                    Text("Swap Kufi links with a colleague")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            Button(action: onAdd) {
                Label("Add a Coffee Buddy…", systemImage: "person.badge.plus")
            }
            .buttonStyle(CoffeeCapsuleButtonStyle())
            .padding(.leading, 52)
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
    let onShowHistory: (Buddy) -> Void

    var body: some View {
        VStack(spacing: 2) {
            ForEach(buddies) { buddy in
                BuddyPanelRow(
                    buddy: buddy,
                    pending: model.pending[buddy.id],
                    meetup: model.meetups[buddy.id],
                    onAsk: { model.askForCoffee(buddy.id) },
                    onCancel: { model.cancelRequest(buddy.id) },
                    onCallOff: { model.callOffMeetup(buddy.id) }
                )
                .contentShape(.rect)
                .contextMenu {
                    Button("Show History…", systemImage: "clock.arrow.circlepath") { onShowHistory(buddy) }
                }
            }
        }
        .padding(4)
        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 14, style: .continuous))
    }
}

private struct BuddyPanelRow: View {
    let buddy: Buddy
    let pending: CoffeeModel.PendingRequest?
    let meetup: Meetup?
    let onAsk: () -> Void
    let onCancel: () -> Void
    let onCallOff: () -> Void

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
            } else if let meetup {
                CountdownBar(start: meetup.answeredAt, end: meetup.at)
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
        } else if let meetup {
            // Counts down on its own; the range must not be empty once the time has come.
            let countdown = Text(timerInterval: min(.now, meetup.at)...meetup.at, countsDown: true)
            Text("Coffee in \(countdown)")
                .monospacedDigit()
        } else {
            Text(buddy.statusLine)
        }
    }

    @ViewBuilder private var trailing: some View {
        if pending != nil {
            Button("Cancel", action: onCancel)
                .buttonStyle(CapsuleButtonStyle())
                .fixedSize()
        } else if meetup != nil {
            Button("Call Off", action: onCallOff)
                .buttonStyle(CapsuleButtonStyle())
                .fixedSize()
                .help("Tell \(buddy.displayName) the coffee is off")
        } else {
            Button(action: onAsk) {
                Label("Ask", systemImage: "cup.and.heat.waves.fill")
            }
            .buttonStyle(CoffeeCapsuleButtonStyle())
            .fixedSize()
            .help("Ask \(buddy.displayName) for coffee")
        }
    }
}

private struct SnoozeBanner: View {
    let silence: SnoozeSchedule.Silence
    let onResume: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "moon.zzz.fill")
                .foregroundStyle(.indigo)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Resume", action: onResume)
                .buttonStyle(CapsuleButtonStyle(tint: .indigo))
                .fixedSize()
                .help(silence.reason == .quietHours
                    ? "Get coffee requests until the next quiet hours start"
                    : "Get coffee requests again")
        }
        .padding(10)
        .background(Color.indigo.opacity(0.12), in: .rect(cornerRadius: 12, style: .continuous))
    }

    private var title: String {
        switch silence.reason {
        case .snooze: "Snoozed until \(silence.until.untilStamp)"
        case .quietHours: "Quiet hours until \(silence.until.untilStamp)"
        }
    }

    private var subtitle: String {
        if let end = silence.thenQuietUntil { return "Then quiet hours until \(end.untilStamp)" }
        return "Coffee requests are declined"
    }
}

/// The latest coffee events, across all buddies.
private struct ActivityList: View {
    @Environment(CoffeeModel.self) private var model
    let items: [CoffeeEvent]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(items) { item in
                HStack(spacing: 8) {
                    BadgeView(badge: item.badge, size: 20)
                    Text(item.text(name: model.name(in: item)))
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Text(item.date.activityStamp)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }
        }
    }
}

extension Date {
    /// "8:00" within a day, "Mon 8:00" after that.
    var untilStamp: String {
        let time = formatted(date: .omitted, time: .shortened)
        guard timeIntervalSinceNow > 24 * 3600 else { return time }
        return "\(formatted(.dateTime.weekday(.abbreviated))) \(time)"
    }

    /// "14:05" today, "Yesterday", "Mon" within the last week, "12 Dec" before that.
    var activityStamp: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return formatted(.dateTime.hour().minute()) }
        if calendar.isDateInYesterday(self) { return "Yesterday" }
        if let weekAgo = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: .now)), self >= weekAgo {
            return formatted(.dateTime.weekday(.abbreviated))
        }
        return formatted(.dateTime.day().month(.abbreviated))
    }
}
