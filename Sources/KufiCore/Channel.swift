import Foundation

/// An ntfy server plus topic. Both Macs subscribe and publish to the same channel.
///
/// On the public ntfy.sh server the topic name is the only thing protecting the
/// channel, so generated topics are long and random.
public struct Channel: Equatable, Sendable {
    public let server: URL
    public let topic: String

    public static let defaultServer = URL(string: "https://ntfy.sh")!

    public init?(server: URL, topic: String) {
        guard Self.isValidTopic(topic) else { return nil }
        self.server = server
        self.topic = topic
    }

    /// Accepts a full invite link (`https://ntfy.sh/kufi-abc`), a link without
    /// scheme (`ntfy.sh/kufi-abc`) or a bare topic (`kufi-abc`, uses ntfy.sh).
    /// Self-hosted servers under a sub-path (`https://example.com/ntfy/kufi-abc`) work too.
    public init?(string raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if Self.isValidTopic(text) {
            self.server = Self.defaultServer
            self.topic = text
            return
        }

        let withScheme = text.contains("://") ? text : "https://" + text
        guard let components = URLComponents(string: withScheme),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = components.host, !host.isEmpty
        else { return nil }

        var pathParts = components.path.split(separator: "/").map(String.init)
        guard let topic = pathParts.popLast(), Self.isValidTopic(topic) else { return nil }

        var serverComponents = URLComponents()
        serverComponents.scheme = scheme
        serverComponents.host = host
        serverComponents.port = components.port
        serverComponents.path = pathParts.isEmpty ? "" : "/" + pathParts.joined(separator: "/")
        guard let server = serverComponents.url else { return nil }

        self.server = server
        self.topic = topic
    }

    /// The URL to publish to; also what you share with your coffee buddy.
    public var url: URL { server.appending(path: topic) }

    /// The streaming subscription endpoint.
    public var subscribeURL: URL { url.appending(path: "json") }

    public var inviteLink: String { url.absoluteString }

    /// Short topics on a public server are easy to guess.
    public var isGuessable: Bool { topic.count < 16 }

    public static func generate(server: URL = defaultServer) -> Channel {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        var generator = SystemRandomNumberGenerator()
        let suffix = String((0..<22).map { _ in alphabet.randomElement(using: &generator)! })
        return Channel(server: server, topic: "kufi-" + suffix)!
    }

    /// ntfy topic rules: 1–64 characters out of `[-_A-Za-z0-9]`.
    public static func isValidTopic(_ topic: String) -> Bool {
        (1...64).contains(topic.count)
            && topic.unicodeScalars.allSatisfy { scalar in
                scalar.isASCII
                    && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_")
            }
    }
}

/// Stored as its invite link, so the saved form stays readable and forward-compatible.
extension Channel: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let link = try container.decode(String.self)
        guard let channel = Channel(string: link) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid channel: \(link)")
        }
        self = channel
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(inviteLink)
    }
}

extension Channel: Hashable {}
