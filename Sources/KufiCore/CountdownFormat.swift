import Foundation

/// How the menu bar shows the time left until a coffee.
public enum CountdownFormat: String, CaseIterable, Sendable {
    /// "4m", then "40s" in the last minute.
    case hybrid
    /// "4m", and "1m" during the last minute.
    case minutes
    /// "04:40"
    case seconds

    public func text(secondsLeft: Int) -> String {
        if showsSeconds(at: secondsLeft) {
            return self == .seconds
                ? String(format: "%02d:%02d", secondsLeft / 60, secondsLeft % 60)
                : "\(secondsLeft)s"
        }
        return "\(Self.minutes(secondsLeft))m"
    }

    /// The number of seconds left at which the text changes next, so it's only updated
    /// when there's something new to show.
    public func nextChange(after secondsLeft: Int) -> Int {
        showsSeconds(at: secondsLeft) ? secondsLeft - 1 : (Self.minutes(secondsLeft) - 1) * 60
    }

    private func showsSeconds(at secondsLeft: Int) -> Bool {
        switch self {
        case .hybrid: secondsLeft <= 60
        case .minutes: false
        case .seconds: true
        }
    }

    /// Rounded up: 5 right after the answer, 1 during the last minute.
    private static func minutes(_ seconds: Int) -> Int {
        (seconds + 59) / 60
    }
}
