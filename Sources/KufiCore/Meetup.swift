import Foundation

/// A coffee agreed on with "In 5 min". Both Kufis count down to the same moment and pop
/// up when it's time. No extra message is needed: each side works out the time from the
/// reply (the one who answered from when they clicked, the one who asked from the time
/// ntfy received the reply), and a `cancel` with the request's id calls it off.
public struct Meetup: Equatable, Sendable {
    /// What "In 5 min" means.
    public static let delay: TimeInterval = 5 * 60
    /// How late the popup may still show, e.g. right after the Mac woke from sleep.
    public static let grace: TimeInterval = 2 * 60

    public enum State: Equatable, Sendable {
        /// Still counting down.
        case upcoming
        /// Time for coffee.
        case due
        /// Too long ago to still pop up.
        case stale
    }

    /// The request that was answered.
    public let requestID: String
    public let buddyID: Buddy.ID
    /// `true` on the Mac that asked, `false` on the one that answered "In 5 min".
    public let youAsked: Bool
    public let answeredAt: Date
    /// When it's time for coffee.
    public let at: Date

    public init(requestID: String, buddyID: Buddy.ID, youAsked: Bool, answeredAt: Date,
                delay: TimeInterval = Meetup.delay) {
        self.requestID = requestID
        self.buddyID = buddyID
        self.youAsked = youAsked
        self.answeredAt = answeredAt
        self.at = answeredAt.addingTimeInterval(delay)
    }

    public func state(at now: Date, grace: TimeInterval = Meetup.grace) -> State {
        if now < at { return .upcoming }
        return now.timeIntervalSince(at) <= grace ? .due : .stale
    }

    /// Whole minutes left, rounded up: 5 right after the answer, 1 during the last minute,
    /// `nil` once it's time. Never more than the full countdown, even if this Mac's clock
    /// is a bit behind ntfy's.
    public func minutesLeft(at now: Date) -> Int? {
        guard state(at: now) == .upcoming else { return nil }
        let seconds = min(at.timeIntervalSince(now), at.timeIntervalSince(answeredAt))
        return Int((seconds / 60).rounded(.up))
    }
}
