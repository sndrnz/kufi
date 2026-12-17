import KufiCore
import SwiftUI

/// Opened by the global shortcut: pick a buddy and ask them, without the mouse.
struct AskChooserView: View {
    @Environment(CoffeeModel.self) private var model
    let chooser: AskChooser

    private static let rowHeight: CGFloat = 48
    private static let visibleRows = 8

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                BadgeView(badge: .coffee, size: 34)
                Text("Who's up for a coffee?")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)

            list

            HStack(spacing: 14) {
                if model.buddies.count > 1 { KeyHint(keys: "↑↓", action: "Select") }
                KeyHint(keys: "↩", action: "Ask")
                if model.buddies.count > 1 {
                    KeyHint(keys: "1–\(min(model.buddies.count, 9))", action: "Ask directly")
                }
                Spacer(minLength: 0)
                KeyHint(keys: "esc", action: "Close")
            }
            .padding(.horizontal, 8)
        }
        .padding(16)
        .frame(width: 400)
        .cardBackground(cornerRadius: 30)
        .shadow(color: .black.opacity(0.22), radius: 28, y: 12)
        .padding(PopupMetrics.shadowMargin)
    }

    @ViewBuilder private var list: some View {
        if model.buddies.count > Self.visibleRows {
            ScrollViewReader { proxy in
                ScrollView { rows }
                    // An always visible scroll bar would take space from the rows.
                    .scrollIndicators(.never)
                    // Half a row more shows that there's more to scroll to.
                    .frame(height: Self.rowHeight * (CGFloat(Self.visibleRows) - 0.5))
                    // Unwrapped, as an optional ID doesn't match any row.
                    .onAppear {
                        if let selection = chooser.selection { proxy.scrollTo(selection) }
                    }
                    .onChange(of: chooser.selection) { _, selection in
                        guard let selection else { return }
                        withAnimation(.snappy(duration: 0.15)) { proxy.scrollTo(selection) }
                    }
            }
        } else {
            rows
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.buddies.enumerated()), id: \.element.id) { index, buddy in
                AskChooserRow(
                    buddy: buddy,
                    number: index < 9 ? index + 1 : nil,
                    pending: model.pending[buddy.id],
                    meetup: model.meetups[buddy.id],
                    isSelected: chooser.selection == buddy.id,
                    onAsk: { chooser.ask(buddy.id) }
                )
                .frame(height: Self.rowHeight)
            }
        }
    }
}

private struct AskChooserRow: View {
    let buddy: Buddy
    let number: Int?
    let pending: CoffeeModel.PendingRequest?
    let meetup: Meetup?
    let isSelected: Bool
    let onAsk: () -> Void
    /// Only highlights: the chooser may open right under the pointer, which must not change
    /// who Return asks.
    @State private var hovering = false

    private var isBusy: Bool { pending != nil || meetup != nil }

    var body: some View {
        Button(action: onAsk) {
            HStack(spacing: 10) {
                BuddyAvatar(buddy: buddy, size: 32)
                VStack(alignment: .leading, spacing: 0) {
                    Text(buddy.displayName)
                        .font(.system(.body, design: .rounded, weight: .semibold))
                    BuddyStatusText(buddy: buddy, pending: pending, meetup: meetup)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 6)
                if isBusy {
                    Image(systemName: pending != nil ? "hourglass" : "timer")
                        .foregroundStyle(.secondary)
                        .frame(width: 22)
                } else {
                    if isSelected {
                        Label("Ask", systemImage: "return")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.accentGradient, in: .capsule)
                    }
                    if let number {
                        KeyCap("\(number)")
                    }
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.primary.opacity(isSelected ? 0.1 : hovering && !isBusy ? 0.05 : 0),
                        in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect)
        }
        // Dims the row while it's disabled.
        .buttonStyle(.plain)
        .disabled(isBusy)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct KeyCap: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 20)
            .background(Color.primary.opacity(0.08), in: .rect(cornerRadius: 6, style: .continuous))
    }
}

private struct KeyHint: View {
    let keys: String
    let action: String

    var body: some View {
        HStack(spacing: 5) {
            KeyCap(keys)
            Text(action)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
