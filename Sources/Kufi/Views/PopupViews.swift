import KufiCore
import SwiftUI

enum PopupMetrics {
    /// Transparent margin around a card so its shadow isn't clipped by the window.
    static let shadowMargin: CGFloat = 40
}

/// Shared look for requests and answers: a glass card with a badge on top.
struct PopupCard<Content: View>: View {
    let badge: Badge
    var animateBadge = false
    @ViewBuilder var content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 16) {
            BadgeView(badge: badge, animate: animateBadge && !reduceMotion)
            content
        }
        .padding(.horizontal, 28)
        .padding(.top, 28)
        .padding(.bottom, 24)
        .frame(width: 400)
        .cardBackground(cornerRadius: 30)
        .shadow(color: .black.opacity(0.22), radius: 28, y: 12)
        .padding(PopupMetrics.shadowMargin)
    }
}

struct PopupTitle: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle {
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Shown on the recipient's screen.
struct RequestPopup: View {
    let senderName: String
    let sentAt: Date
    let expiresAt: Date
    let onAnswer: (CoffeeAnswer) -> Void

    var body: some View {
        PopupCard(badge: .coffee, animateBadge: true) {
            VStack(spacing: 4) {
                PopupTitle(title: "\(senderName) wants to grab a coffee")
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    Text(Self.age(of: sentAt, now: context.date))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 8) {
                Button("Not now") { onAnswer(.cantRightNow) }
                    .buttonStyle(PillButtonStyle())
                Button("In 5 min") { onAnswer(.fiveMinutes) }
                    .buttonStyle(PillButtonStyle())
                Button { onAnswer(.onMyWay) } label: {
                    Label("Let's go", systemImage: "figure.walk")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
            }
            .padding(.top, 4)

            CountdownBar(start: sentAt, end: expiresAt)
                .help("Expires after 10 minutes")
        }
    }

    static func age(of date: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        return minutes < 1 ? "just now" : "\(minutes) min ago"
    }
}

/// Thin bar that shrinks until the request expires.
struct CountdownBar: View {
    let start: Date
    let end: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let total = max(end.timeIntervalSince(start), 1)
            let fraction = min(max(end.timeIntervalSince(context.date) / total, 0), 1)
            GeometryReader { geometry in
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(.accentGradient)
                            .frame(width: geometry.size.width * fraction)
                            .animation(.linear(duration: 1), value: fraction)
                    }
            }
        }
        .frame(height: 4)
    }
}

/// Centered answer popup on the requester's screen. Click to dismiss.
struct MessagePopup: View {
    let badge: Badge
    let title: String
    let subtitle: String?

    var body: some View {
        PopupCard(badge: badge) {
            PopupTitle(title: title, subtitle: subtitle)
        }
        .contentShape(.rect)
    }
}

/// Compact notice in the lower third (request sent, errors, cancellations).
struct ToastView: View {
    let badge: Badge
    let title: String
    let subtitle: String?

    var body: some View {
        HStack(spacing: 12) {
            BadgeView(badge: badge, size: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(.headline, design: .rounded))
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 10)
        .padding(.trailing, 20)
        .padding(.vertical, 10)
        .frame(width: 360)
        .cardBackground(cornerRadius: 29)
        .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
        .padding(30)
        .contentShape(.rect)
    }
}

#Preview("Request") {
    RequestPopup(senderName: "Alex", sentAt: .now.addingTimeInterval(-90),
                 expiresAt: .now.addingTimeInterval(510)) { _ in }
}

#Preview("Answer") {
    let answer = CoffeeAnswer.onMyWay
    MessagePopup(badge: answer.badge, title: answer.title(name: "Alex"), subtitle: answer.subtitle)
}

#Preview("Toast") {
    ToastView(badge: .sent, title: "Coffee request sent", subtitle: "Waiting for an answer…")
}
