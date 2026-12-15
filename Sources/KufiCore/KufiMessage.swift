import Foundation

/// How someone answered a coffee request.
public enum CoffeeAnswer: String, Codable, Sendable, CaseIterable {
    case onMyWay
    case fiveMinutes
    case cantRightNow
    /// Sent automatically while the recipient has snoozed Kufi.
    case snoozed
    /// Sent automatically when the request popup expired without an answer.
    case missed
}

/// The payload Kufi puts into the body of an ntfy message.
public struct KufiMessage: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case request
        case reply
        case cancel
        /// "Add me as your coffee buddy." Sent to the other side's home channel with
        /// our `publicKey`, after pasting their link.
        case add
        /// "I'm here, this is my name." Sent on a buddy's channel after adding them, in
        /// answer to the first hello from someone new, and after changing your name.
        case hello
        /// "I removed you as a coffee buddy."
        case bye
        // Kufi versions that don't know a kind fail to decode it and ignore the message.
    }

    /// Marker so we can ignore unrelated messages that end up on the topic.
    public var app: String
    public var version: Int
    public var kind: Kind
    /// Identifies the coffee request. Replies and cancels refer to the request's id.
    /// For `add`, `hello` and `bye` it's just a unique message id.
    public var requestID: String
    /// Random per-installation id, used to ignore our own messages.
    public var senderID: String
    public var senderName: String
    public var answer: CoffeeAnswer?
    /// Base64URL-encoded public key; only on `add`.
    public var publicKey: String?

    public static let appMarker = "kufi"
    public static let currentVersion = 1

    public init(
        kind: Kind,
        requestID: String,
        senderID: String,
        senderName: String,
        answer: CoffeeAnswer? = nil,
        publicKey: String? = nil
    ) {
        self.app = Self.appMarker
        self.version = Self.currentVersion
        self.kind = kind
        self.requestID = requestID
        self.senderID = senderID
        self.senderName = senderName
        self.answer = answer
        self.publicKey = publicKey
    }

    public func encoded() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // Encoding a struct of plain strings cannot fail.
        let data = try! encoder.encode(self)
        return String(decoding: data, as: UTF8.self)
    }

    /// Returns `nil` for anything that isn't a Kufi message.
    public static func decode(_ text: String) -> KufiMessage? {
        guard let message = try? JSONDecoder().decode(KufiMessage.self, from: Data(text.utf8)),
              message.app == appMarker
        else { return nil }
        return message
    }
}
