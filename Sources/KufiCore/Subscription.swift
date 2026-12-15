import Foundation

/// One streaming connection to an ntfy server. ntfy can stream several topics over a
/// single connection (`/topic1,topic2/json`), so all contacts on the same server share one.
public struct Subscription: Equatable, Sendable {
    public let server: URL
    /// Sorted and de-duplicated.
    public let topics: [String]

    public var url: URL { server.appending(path: topics.joined(separator: ",")).appending(path: "json") }

    /// Groups channels by server, in a stable order.
    public static func group(_ channels: [Channel]) -> [Subscription] {
        Dictionary(grouping: channels, by: \.server)
            .map { server, channels in
                Subscription(server: server, topics: Set(channels.map(\.topic)).sorted())
            }
            .sorted { $0.server.absoluteString < $1.server.absoluteString }
    }

    /// The channel a received event belongs to.
    public func channel(forTopic topic: String?) -> Channel? {
        guard let topic, topics.contains(topic) else { return nil }
        return Channel(server: server, topic: topic)
    }
}
