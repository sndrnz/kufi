import CryptoKit
import Foundation

/// This Kufi's key pair. The public key is part of your buddy link; the private key never
/// leaves the Mac. Two Kufis combine their keys to find a private channel only they know.
public struct Identity: @unchecked Sendable {
    private let privateKey: Curve25519.KeyAgreement.PrivateKey

    public init() {
        privateKey = Curve25519.KeyAgreement.PrivateKey()
    }

    public init?(rawRepresentation: Data) {
        guard let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: rawRepresentation) else {
            return nil
        }
        privateKey = key
    }

    public var rawRepresentation: Data { privateKey.rawRepresentation }
    public var publicKey: Data { privateKey.publicKey.rawRepresentation }

    /// Where others send "add me" messages: `kufi-<public key>`.
    public func homeChannel(server: URL = Channel.defaultServer) -> Channel {
        Channel(server: server, topic: BuddyLink.topicPrefix + Base64URL.encode(publicKey))!
    }

    /// The private channel shared with the owner of `peerKey`. Both sides get the same
    /// result (X25519 + HKDF); someone who only sees the two public keys can't compute it.
    public func pairChannel(with peerKey: Data, server: URL) -> Channel? {
        guard let peer = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: peerKey),
              let secret = try? privateKey.sharedSecretFromKeyAgreement(with: peer)
        else { return nil }
        let key = secret.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: Data("kufi".utf8),
            sharedInfo: Data("pair-channel-v1".utf8),
            outputByteCount: 24
        )
        let bytes = key.withUnsafeBytes { Data($0) }
        return Channel(server: server, topic: "kufi-p-" + Base64URL.encode(bytes))
    }
}

/// Your personal Kufi link, e.g. `https://ntfy.sh/kufi-<public key>?name=Sandro`.
/// The name is only a hint, so a new buddy shows up with a name right away.
public struct BuddyLink: Equatable, Sendable {
    public static let topicPrefix = "kufi-"

    /// The owner's home channel.
    public let channel: Channel
    public let publicKey: Data
    public let name: String?

    public init(identity: Identity, server: URL = Channel.defaultServer, name: String?) {
        channel = identity.homeChannel(server: server)
        publicKey = identity.publicKey
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmed?.isEmpty == false ? trimmed : nil
    }

    public init?(string raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let channel = Channel(string: text),
              channel.topic.hasPrefix(Self.topicPrefix),
              let key = Base64URL.decode(String(channel.topic.dropFirst(Self.topicPrefix.count))),
              key.count == 32
        else { return nil }
        self.channel = channel
        publicKey = key

        let withScheme = text.contains("://") ? text : "https://" + text
        let name = URLComponents(string: withScheme)?.queryItems?
            .first { $0.name == "name" }?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = name?.isEmpty == false ? name : nil
    }

    public var link: String {
        var components = URLComponents(url: channel.url, resolvingAgainstBaseURL: false)!
        if let name {
            components.queryItems = [URLQueryItem(name: "name", value: name)]
        }
        return components.url!.absoluteString
    }
}

/// URL- and ntfy-topic-safe Base64 (`-` and `_`, no padding).
public enum Base64URL {
    public static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func decode(_ text: String) -> Data? {
        var base64 = text
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64)
    }
}
