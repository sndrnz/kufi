import Foundation

/// Someone you can ask for coffee. Each buddy has a private channel that only the two
/// of you know, so a request on that channel is meant for exactly that person.
public struct Buddy: Codable, Identifiable, Equatable, Sendable {
    public enum Origin: String, Codable, Sendable {
        /// You pasted their link.
        case youAdded
        /// They pasted your link.
        case theyAdded
        /// The single shared channel from before buddies existed.
        case migrated
    }

    public var id: UUID
    public var channel: Channel
    /// The name the other side sent us; empty until we know it.
    public var name: String
    /// The other side's installation id (`KufiMessage.senderID`).
    public var peerID: String?
    /// The other side's public key; `nil` for a migrated buddy.
    public var peerKey: Data?
    public var origin: Origin
    public var addedAt: Date
    public var lastCoffeeAt: Date?
    /// The color you picked for them, by name; `nil` for the app's accent color. Only on this
    /// Mac, they never see it. A plain string, so a color this version doesn't know (e.g.
    /// after a downgrade) can't make the whole list unreadable.
    public var color: String?

    public init(
        id: UUID = UUID(),
        channel: Channel,
        name: String = "",
        peerID: String? = nil,
        peerKey: Data? = nil,
        origin: Origin,
        addedAt: Date = .now,
        lastCoffeeAt: Date? = nil,
        color: String? = nil
    ) {
        self.id = id
        self.channel = channel
        self.name = name
        self.peerID = peerID
        self.peerKey = peerKey
        self.origin = origin
        self.addedAt = addedAt
        self.lastCoffeeAt = lastCoffeeAt
        self.color = color
    }

    public static let placeholderName = "Coffee buddy"

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.placeholderName : trimmed
    }

    /// Updates name and peer id from a message the other side sent on our channel.
    /// Returns `true` if this was the first time we heard from them (so we should say hello back).
    @discardableResult
    public mutating func learn(from message: KufiMessage) -> Bool {
        let isNew = peerID != message.senderID
        peerID = message.senderID
        let trimmed = message.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { name = trimmed }
        return isNew
    }

    /// The single shared channel from before Kufi had buddies becomes the first buddy.
    /// The name is filled in from the next message.
    public static func migrated(from legacy: Channel, now: Date = .now) -> Buddy {
        Buddy(channel: legacy, origin: .migrated, addedAt: now)
    }

    public static func encodeList(_ buddies: [Buddy]) -> Data {
        // Encoding plain values cannot fail.
        try! JSONEncoder().encode(buddies)
    }

    public static func decodeList(_ data: Data) -> [Buddy]? {
        try? JSONDecoder().decode([Buddy].self, from: data)
    }
}
