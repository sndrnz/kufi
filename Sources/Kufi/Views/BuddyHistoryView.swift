import KufiCore
import SwiftUI

/// Everything that happened with one coffee buddy, grouped by day, newest first.
struct BuddyHistoryView: View {
    @Environment(CoffeeModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let buddy: Buddy

    var body: some View {
        let events = model.history(with: buddy.id)

        VStack(spacing: 0) {
            header(events)
            Divider()
            if events.isEmpty {
                ContentUnavailableView(
                    "No coffee history yet",
                    systemImage: "cup.and.saucer",
                    description: Text("Requests and answers with \(buddy.displayName) will show up here.")
                )
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(Self.days(of: events), id: \.day) { group in
                            SettingsSection(Self.title(of: group.day)) {
                                ForEach(Array(group.events.enumerated()), id: \.element.id) { index, event in
                                    if index > 0 { SettingsDivider() }
                                    HistoryRow(event: event, name: buddy.displayName)
                                }
                            }
                        }
                    }
                    .padding(20)
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 440, height: 500)
    }

    private func header(_ events: [CoffeeEvent]) -> some View {
        HStack(spacing: 12) {
            BuddyAvatar(buddy: buddy, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(buddy.displayName)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                Text(Self.summary(coffees: events.count(where: \.isCoffee), buddy: buddy))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(20)
    }

    /// "3 coffees together · Last coffee 2 hours ago".
    static func summary(coffees: Int, buddy: Buddy) -> String {
        let count = switch coffees {
        case 0: "No coffees yet"
        case 1: "1 coffee together"
        default: "\(coffees) coffees together"
        }
        return buddy.lastCoffeeAt == nil ? count : "\(count) · \(buddy.statusLine)"
    }

    /// Groups events (newest first) by calendar day, keeping the order.
    static func days(of events: [CoffeeEvent]) -> [(day: Date, events: [CoffeeEvent])] {
        let calendar = Calendar.current
        var groups: [(day: Date, events: [CoffeeEvent])] = []
        for event in events {
            let day = calendar.startOfDay(for: event.date)
            if groups.last?.day == day {
                groups[groups.count - 1].events.append(event)
            } else {
                groups.append((day, [event]))
            }
        }
        return groups
    }

    /// "Today", "Yesterday", "Monday, 14 December" (with the year if it's not this year).
    static func title(of day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        let format = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        return calendar.isDate(day, equalTo: .now, toGranularity: .year)
            ? day.formatted(format)
            : day.formatted(format.year())
    }
}

private struct HistoryRow: View {
    let event: CoffeeEvent
    let name: String

    var body: some View {
        HStack(spacing: 10) {
            BadgeView(badge: event.badge, size: 22)
            Text(event.text(name: name))
                .lineLimit(2)
            Spacer(minLength: 8)
            Text(event.date, format: .dateTime.hour().minute())
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
