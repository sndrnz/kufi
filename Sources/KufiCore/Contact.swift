import Foundation

/// Someone you can ask for coffee. Each contact has its own private channel that only
/// the two of you know, so a request on that channel is meant for exactly that person.
public struct Contact: Codable, Identifiable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
        /// Waiting for the other side to join and say hello.
        case invited
        case connected
        /// The other side removed you; requests would go nowhere.
        case removedByPeer
    }

    public var id: UUID
    public var channel: Channel
    /// The name the other side sent us; empty until we've heard from them.
    public var name: String
    /// The other side's installation id (`KufiMessage.senderID`).
    public var peerID: String?
    public var status: Status
    public var addedAt: Date
    public var lastCoffeeAt: Date?

    public init(
        id: UUID = UUID(),
        channel: Channel,
        name: String = "",
        peerID: String? = nil,
        status: Status = .invited,
        addedAt: Date = .now,
        lastCoffeeAt: Date? = nil
    ) {
        self.id = id
        self.channel = channel
        self.name = name
        self.peerID = peerID
        self.status = status
        self.addedAt = addedAt
        self.lastCoffeeAt = lastCoffeeAt
    }

    public static let placeholderName = "Coffee buddy"

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.placeholderName : trimmed
    }

    public var canAsk: Bool { status == .connected }

    /// Updates name, peer id and status from a message the other side sent on our channel.
    /// Returns `true` if this was the first time we heard from them (so we should say hello back).
    @discardableResult
    public mutating func learn(from message: KufiMessage) -> Bool {
        let isNew = peerID != message.senderID
        peerID = message.senderID
        let trimmed = message.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { name = trimmed }
        if message.kind == .bye {
            status = .removedByPeer
        } else {
            status = .connected
        }
        return isNew
    }

    /// The single shared channel from before Kufi had contacts becomes the first contact.
    /// The two Macs were already paired, so it starts out connected; the name is filled
    /// in from the next message.
    public static func migrated(from legacy: Channel, now: Date = .now) -> Contact {
        Contact(channel: legacy, status: .connected, addedAt: now)
    }

    public static func encodeList(_ contacts: [Contact]) -> Data {
        // Encoding plain values cannot fail.
        try! JSONEncoder().encode(contacts)
    }

    public static func decodeList(_ data: Data) -> [Contact]? {
        try? JSONDecoder().decode([Contact].self, from: data)
    }
}
