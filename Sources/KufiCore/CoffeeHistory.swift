import Foundation

/// Something that happened with a coffee buddy: shown under "Recent" in the menu bar
/// and in that buddy's history.
public struct CoffeeEvent: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: Codable, Equatable, Sendable {
        /// You asked them for coffee.
        case youAsked
        /// You cancelled your request before they answered.
        case youCancelled
        /// They pasted your link.
        case theyAdded
        /// They removed you as a coffee buddy.
        case theyRemoved
        /// They answered your request.
        case theyAnswered(CoffeeAnswer)
        /// Nobody answered your request in time.
        case noAnswer
        /// They cancelled their request before you answered.
        case theyCancelled
        /// You answered their request: `.missed` if the popup expired, `.snoozed` if
        /// Kufi declined it for you while snoozed.
        case youAnswered(CoffeeAnswer)
        /// You called off a coffee agreed on with "In 5 min".
        case youCalledOff
        /// They called off a coffee agreed on with "In 5 min".
        case theyCalledOff
    }

    public var id: UUID
    public var kind: Kind
    /// `nil` if the buddy was already gone when it happened.
    public var buddyID: Buddy.ID?
    /// Their name at the time, for when they've been removed since.
    public var buddyName: String
    public var date: Date

    public init(id: UUID = UUID(), kind: Kind, buddyID: Buddy.ID?, buddyName: String, date: Date = .now) {
        self.id = id
        self.kind = kind
        self.buddyID = buddyID
        self.buddyName = buddyName
        self.date = date
    }

    /// A coffee you both agreed on (in either direction).
    public var isCoffee: Bool {
        switch kind {
        case .theyAnswered(let answer), .youAnswered(let answer): answer.isPositive
        default: false
        }
    }
}

extension CoffeeAnswer {
    public var isPositive: Bool { self == .onMyWay || self == .fiveMinutes }
}

/// Every coffee event, newest first, so it survives restarts.
public struct CoffeeHistory: Equatable, Sendable {
    /// Coffee events are rare (a handful a day), so this lasts for years while keeping
    /// the stored list small.
    public static let limit = 2000

    public private(set) var events: [CoffeeEvent]

    public init(events: [CoffeeEvent] = []) {
        self.events = events.sorted { $0.date > $1.date }
        trim()
    }

    public mutating func record(_ event: CoffeeEvent) {
        let index = events.firstIndex { $0.date <= event.date } ?? events.endIndex
        events.insert(event, at: index)
        trim()
    }

    public func recent(_ count: Int) -> [CoffeeEvent] {
        Array(events.prefix(count))
    }

    public func events(with buddyID: Buddy.ID) -> [CoffeeEvent] {
        events.filter { $0.buddyID == buddyID }
    }

    /// Who you asked for coffee last, out of these buddies.
    public func lastAsked(among ids: [Buddy.ID]) -> Buddy.ID? {
        events.first { $0.kind == .youAsked && $0.buddyID.map(ids.contains) == true }?.buddyID
    }

    /// Moves a buddy's history to another entry for the same person (when a migrated
    /// buddy is replaced by one on a new private channel).
    public mutating func reassign(from old: Buddy.ID, to new: Buddy.ID) {
        for index in events.indices where events[index].buddyID == old {
            events[index].buddyID = new
        }
    }

    private mutating func trim() {
        if events.count > Self.limit { events.removeLast(events.count - Self.limit) }
    }

    public func encoded() -> Data {
        // Encoding plain values cannot fail.
        try! JSONEncoder().encode(events)
    }

    /// Skips entries it can't read (e.g. kinds added by a newer Kufi) instead of
    /// dropping the whole history.
    public static func decode(_ data: Data) -> CoffeeHistory? {
        guard let entries = try? JSONDecoder().decode([Lenient].self, from: data) else { return nil }
        return CoffeeHistory(events: entries.compactMap(\.event))
    }

    private struct Lenient: Decodable {
        let event: CoffeeEvent?
        init(from decoder: Decoder) throws {
            event = try? CoffeeEvent(from: decoder)
        }
    }
}
