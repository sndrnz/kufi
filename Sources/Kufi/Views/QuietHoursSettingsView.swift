import KufiCore
import SwiftUI

/// Settings → General → Quiet hours: the times you're available, as everything else is quiet.
struct QuietHoursSection: View {
    @Environment(CoffeeModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        let hours = settings.quietHours

        SettingsSection("Quiet hours") {
            SettingsRow("Snooze on a schedule", subtitle: "Declines coffee requests outside the hours you choose") {
                SettingsSwitch("Snooze on a schedule", isOn: $settings.quietHoursEnabled)
            }
            if settings.quietHoursEnabled {
                SettingsDivider()
                SettingsRow("Available", subtitle: hours.isAllDay ? "All day" : hours.endsNextDay ? "Until the next day" : nil) {
                    HStack(spacing: 10) {
                        TimeField(title: "Available from", minutes: $settings.quietHours.availableFrom)
                        Text("to").foregroundStyle(.secondary)
                        TimeField(title: "Available until", minutes: $settings.quietHours.availableTo)
                    }
                    // The steppers are drawn a little outside of their frame.
                    .padding(.trailing, 4)
                }
                SettingsDivider()
                SettingsRow("Days") {
                    WeekdayPicker(selection: $settings.quietHours.availableDays)
                }
            }
        }
    }
}

/// Edits minutes after midnight.
private struct TimeField: View {
    let title: String
    @Binding var minutes: Int

    var body: some View {
        DatePicker(title, selection: date, displayedComponents: .hourAndMinute)
            .datePickerStyle(.stepperField)
            .labelsHidden()
            .fixedSize()
            .accentTint()
    }

    /// On a fixed day, so a daylight saving change today can't get in the way.
    private var date: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0,
                                  of: Date(timeIntervalSinceReferenceDate: 0)) ?? .now
        } set: { date in
            let time = Calendar.current.dateComponents([.hour, .minute], from: date)
            minutes = (time.hour ?? 0) * 60 + (time.minute ?? 0)
        }
    }
}

/// One circle per weekday, starting with the first day of the week here. At least one stays on.
private struct WeekdayPicker: View {
    @Binding var selection: Set<Int>

    var body: some View {
        let calendar = Calendar.current
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { offset in
                let day = (calendar.firstWeekday - 1 + offset) % 7 + 1
                let name = calendar.standaloneWeekdaySymbols[day - 1]
                let isOn = selection.contains(day)
                Button { toggle(day) } label: {
                    Text(calendar.veryShortStandaloneWeekdaySymbols[day - 1])
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .frame(width: 24, height: 24)
                        .background(isOn ? AnyShapeStyle(.accentGradient) : AnyShapeStyle(Color.primary.opacity(0.08)),
                                    in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .help(name)
                .accessibilityLabel(name)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func toggle(_ day: Int) {
        var days = selection
        if days.remove(day) == nil { days.insert(day) }
        if !days.isEmpty { selection = days }
    }
}
