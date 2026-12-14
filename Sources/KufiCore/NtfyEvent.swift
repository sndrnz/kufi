import Foundation

/// One line of ntfy's JSON stream (`GET /<topic>/json`).
/// See https://docs.ntfy.sh/subscribe/api/#json-message-format
public struct NtfyEvent: Decodable, Sendable, Equatable {
    public let id: String
    /// Unix timestamp (seconds) when the server received the message.
    public let time: Int
    /// `open`, `keepalive`, `message` or `poll_request`.
    public let event: String
    public let topic: String?
    public let message: String?

    public var date: Date { Date(timeIntervalSince1970: TimeInterval(time)) }
    public var isMessage: Bool { event == "message" }

    public init(id: String, time: Int, event: String, topic: String? = nil, message: String? = nil) {
        self.id = id
        self.time = time
        self.event = event
        self.topic = topic
        self.message = message
    }

    public static func parse(line: String) -> NtfyEvent? {
        try? JSONDecoder().decode(NtfyEvent.self, from: Data(line.utf8))
    }
}
