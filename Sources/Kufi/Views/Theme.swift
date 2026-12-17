import AppKit
import KufiCore
import SwiftUI

// MARK: - Badges

/// A round, gradient-filled SF Symbol used on popups and in the activity list.
struct Badge {
    let symbol: String
    /// `nil` for the accent color from the settings.
    var colors: [Color]?

    static let coffee = Badge(symbol: "cup.and.heat.waves.fill")
    static let sent = Badge(symbol: "paperplane.fill")
    static let waiting = Badge(symbol: "hourglass")
    static let warning = Badge(symbol: "exclamationmark.triangle.fill", colors: [.orange, .red])
    static let cancelled = Badge(symbol: "xmark", colors: [Color(white: 0.6), Color(white: 0.4)])
    static let noAnswer = Badge(symbol: "hourglass.bottomhalf.filled", colors: [Color(white: 0.6), Color(white: 0.4)])
    static let snoozed = Badge(symbol: "moon.zzz.fill", colors: [.indigo, .purple])
    static let missed = Badge(symbol: "bell.badge.fill", colors: [.orange, .pink])
    static let whatsNew = Badge(symbol: "sparkles")
    static let update = Badge(symbol: "arrow.down")
}

struct BadgeView: View {
    let badge: Badge
    var size: CGFloat = 72
    var animate = false
    @Environment(\.accentTheme) private var accentTheme

    var body: some View {
        let colors = badge.colors ?? accentTheme.gradientColors
        Image(systemName: badge.symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .symbolEffect(.wiggle, options: .repeat(.periodic(delay: 1.2)), isActive: animate)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: .circle)
            .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
            .shadow(color: (colors.last ?? .black).opacity(0.35), radius: size * 0.14, y: size * 0.06)
    }
}

extension CoffeeAnswer {
    var badge: Badge {
        switch self {
        case .onMyWay: Badge(symbol: "figure.walk", colors: [.mint, .green])
        case .fiveMinutes: Badge(symbol: "clock.fill", colors: [.yellow, .orange])
        case .cantRightNow: Badge(symbol: "hand.raised.fill", colors: [.pink, .red])
        case .snoozed: .snoozed
        case .missed: Badge(symbol: "eye.slash.fill", colors: [Color(white: 0.6), Color(white: 0.4)])
        }
    }

    /// How the requester sees the answer.
    func title(name: String) -> String {
        switch self {
        case .onMyWay: "\(name) is on the way!"
        case .fiveMinutes: "\(name) will be there in 5 min"
        case .cantRightNow: "\(name) can't right now"
        case .snoozed: "\(name) is in do-not-disturb mode"
        case .missed: "\(name) didn't see it"
        }
    }

    var subtitle: String? {
        switch self {
        case .onMyWay: "See you at the coffee machine ☕"
        case .fiveMinutes: "Kufi tells you both when it's time."
        case .cantRightNow: "Maybe later?"
        case .snoozed: "Kufi is snoozed on their Mac."
        case .missed: "Maybe walk over?"
        }
    }

    var shortLabel: String {
        switch self {
        case .onMyWay: "Let's go"
        case .fiveMinutes: "In 5 min"
        case .cantRightNow: "Not now"
        case .snoozed: "Snoozed"
        case .missed: "Missed"
        }
    }
}

extension CoffeeEvent {
    var badge: Badge {
        switch kind {
        case .youAsked: .sent
        case .youCancelled: .cancelled
        case .theyAdded: .sent
        case .theyRemoved, .theyCancelled, .youCalledOff, .theyCalledOff: .cancelled
        case .theyAnswered(let answer): answer.badge
        case .noAnswer: .noAnswer
        case .youAnswered(.missed): .missed
        case .youAnswered(let answer): answer.badge
        }
    }

    /// - Parameter name: the buddy's name (their current one, if they're still a buddy).
    func text(name: String) -> String {
        switch kind {
        case .youAsked: "You asked \(name) for coffee"
        case .youCancelled: "You cancelled your request to \(name)"
        case .theyAdded: "\(name) added you as a coffee buddy"
        case .theyRemoved: "\(name) removed you as a coffee buddy"
        case .theyAnswered(let answer): answer.title(name: name)
        case .noAnswer: "\(name) didn't answer"
        case .theyCancelled: "\(name) cancelled the coffee"
        case .youCalledOff: "You called off the coffee with \(name)"
        case .theyCalledOff: "\(name) called off the coffee"
        case .youAnswered(.missed): "You missed a coffee from \(name)"
        case .youAnswered(.snoozed): "\(name) asked while you were snoozed"
        case .youAnswered(let answer): "You told \(name): \(answer.shortLabel)"
        }
    }
}

// MARK: - Cards

extension EnvironmentValues {
    /// Debug snapshots can't render glass or materials, so they use a solid card instead.
    @Entry var opaqueCards = false
}

private struct CardBackground: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.opaqueCards) private var opaqueCards

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if opaqueCards {
            content.background(Color(nsColor: .windowBackgroundColor), in: shape)
        } else {
            content.glassEffect(.regular, in: shape)
        }
    }
}

extension View {
    /// Liquid Glass card.
    func cardBackground(cornerRadius: CGFloat) -> some View {
        modifier(CardBackground(cornerRadius: cornerRadius))
    }
}

// MARK: - Buttons

/// Capsule buttons for the popups. Custom-drawn so they keep their colors even though
/// the popup never becomes the active window (system styles look disabled there).
struct PillButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        PillButton(configuration: configuration, prominent: prominent)
    }

    private struct PillButton: View {
        let configuration: ButtonStyleConfiguration
        let prominent: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 38)
                .foregroundStyle(prominent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background {
                    if prominent {
                        Capsule().fill(.accentGradient)
                            .overlay(Capsule().fill(.white.opacity(hovering ? 0.12 : 0)))
                    } else {
                        Capsule().fill(Color.primary.opacity(hovering ? 0.14 : 0.08))
                    }
                }
                .contentShape(.capsule)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(.snappy(duration: 0.15), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

/// Small tinted capsule button (Cancel / Resume in the menu bar panel).
struct CapsuleButtonStyle: ButtonStyle {
    var tint: Color = .primary

    func makeBody(configuration: Configuration) -> some View {
        CapsuleBody(configuration: configuration, tint: tint)
    }

    private struct CapsuleBody: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(tint.opacity(hovering ? 0.2 : 0.12)))
                .contentShape(.capsule)
                .scaleEffect(configuration.isPressed ? 0.95 : 1)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

/// White label on the accent gradient (Ask, Add a Coffee Buddy). Solid, so it reads the
/// same in light and dark mode.
struct CoffeeCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CoffeeCapsule(configuration: configuration)
    }

    private struct CoffeeCapsule: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.accentGradient, in: .capsule)
                .overlay(Capsule().fill(.white.opacity(hovering && isEnabled ? 0.12 : 0)))
                .contentShape(.capsule)
                .opacity(isEnabled ? 1 : 0.5)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(.snappy(duration: 0.15), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

/// Round icon button with a hover highlight (menu bar panel footer).
struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        IconButton(configuration: configuration)
    }

    private struct IconButton: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(hovering ? 0.1 : 0)))
                .contentShape(.circle)
                .scaleEffect(configuration.isPressed ? 0.92 : 1)
                .onHover { hovering = $0 }
        }
    }
}

/// Button that only adds a hover highlight and press effect to a custom label.
struct HoverPressStyle: ButtonStyle {
    var cornerRadius: CGFloat = 14

    func makeBody(configuration: Configuration) -> some View {
        HoverPressBody(configuration: configuration, cornerRadius: cornerRadius)
    }

    private struct HoverPressBody: View {
        let configuration: ButtonStyleConfiguration
        let cornerRadius: CGFloat
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.white.opacity(hovering && isEnabled ? 0.1 : 0))
                        .allowsHitTesting(false)
                )
                .opacity(isEnabled ? 1 : 0.5)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.snappy(duration: 0.15), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

// MARK: - Status

struct StatusPill: View {
    let state: NtfyClient.State

    var body: some View {
        let (text, color): (String, Color) = switch state {
        case .connected: ("Online", .green)
        case .connecting: ("Connecting", .orange)
        case .idle: ("Offline", .gray)
        case .retrying: ("Offline", .red)
        }
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.15), in: .capsule)
        .help(helpText)
    }

    private var helpText: String {
        if case .retrying(let error) = state { return "Can't reach the server: \(error)" }
        return ""
    }
}

// MARK: - Buddies

/// Initials on a circle in the accent color.
struct BuddyAvatar: View {
    let buddy: Buddy
    var size: CGFloat = 30

    var body: some View {
        Text(Self.initials(of: buddy.displayName))
            .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(.accentGradient, in: .circle)
    }

    static func initials(of name: String) -> String {
        let words = name.split(separator: " ").prefix(2)
        return words.compactMap(\.first).map(String.init).joined().uppercased()
    }
}

/// What's going on with a buddy: waiting for an answer, about to have coffee, or the last one.
struct BuddyStatusText: View {
    let buddy: Buddy
    let pending: CoffeeModel.PendingRequest?
    let meetup: Meetup?

    var body: some View {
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
}

extension Buddy {
    /// "Last coffee 2 hours ago", "Added you today", "Added 12 Dec".
    var statusLine: String {
        if let lastCoffeeAt {
            return "Last coffee \(lastCoffeeAt.formatted(.relative(presentation: .named)))"
        }
        let when = Calendar.current.isDateInToday(addedAt)
            ? "today"
            : addedAt.formatted(.dateTime.day().month())
        return switch origin {
        case .theyAdded: "Added you \(when)"
        case .youAdded: "Added \(when)"
        case .migrated: "Your coffee buddy"
        }
    }
}
