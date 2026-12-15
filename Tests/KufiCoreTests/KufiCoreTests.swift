import Foundation
import Testing
@testable import KufiCore

@Suite struct KufiMessageTests {
    @Test func roundTrip() {
        let message = KufiMessage(
            kind: .reply, requestID: "r1", senderID: "s1", senderName: "Alex", answer: .fiveMinutes
        )
        #expect(KufiMessage.decode(message.encoded()) == message)
    }

    @Test func ignoresForeignMessages() {
        #expect(KufiMessage.decode("hello from curl") == nil)
        #expect(KufiMessage.decode(#"{"app":"other","version":1,"kind":"request","requestID":"r","senderID":"s","senderName":"n"}"#) == nil)
    }
}

@Suite struct NtfyEventTests {
    @Test func parsesMessageLine() throws {
        let line = #"{"id":"abc","time":1700000000,"expires":1700043200,"event":"message","topic":"kufi-x","message":"hi"}"#
        let event = try #require(NtfyEvent.parse(line: line))
        #expect(event.isMessage)
        #expect(event.message == "hi")
        #expect(event.date == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func parsesKeepalive() throws {
        let event = try #require(NtfyEvent.parse(line: #"{"id":"k","time":1,"event":"keepalive","topic":"t"}"#))
        #expect(!event.isMessage)
        #expect(event.message == nil)
    }
}

@Suite struct ChannelTests {
    @Test func parsesInviteLink() throws {
        let channel = try #require(Channel(string: "  https://ntfy.sh/kufi-abc123\n"))
        #expect(channel.server == URL(string: "https://ntfy.sh"))
        #expect(channel.topic == "kufi-abc123")
        #expect(channel.inviteLink == "https://ntfy.sh/kufi-abc123")
        #expect(channel.subscribeURL.absoluteString == "https://ntfy.sh/kufi-abc123/json")
    }

    @Test func parsesWithoutSchemeAndBareTopic() throws {
        #expect(try #require(Channel(string: "ntfy.sh/kufi-abc")).inviteLink == "https://ntfy.sh/kufi-abc")
        #expect(try #require(Channel(string: "kufi-abc")).inviteLink == "https://ntfy.sh/kufi-abc")
    }

    @Test func parsesSelfHostedWithPortAndPath() throws {
        let channel = try #require(Channel(string: "http://192.168.1.5:8080/ntfy/coffee"))
        #expect(channel.server.absoluteString == "http://192.168.1.5:8080/ntfy")
        #expect(channel.topic == "coffee")
        #expect(channel.inviteLink == "http://192.168.1.5:8080/ntfy/coffee")
    }

    @Test func rejectsInvalidInput() {
        #expect(Channel(string: "") == nil)
        #expect(Channel(string: "https://ntfy.sh/") == nil)
        #expect(Channel(string: "https://ntfy.sh/has space") == nil)
        #expect(Channel(string: "ftp://ntfy.sh/kufi") == nil)
        #expect(Channel(string: "https://ntfy.sh/kufi-ä") == nil)
    }

    @Test func generatesLongRandomTopics() {
        let a = Channel.generate(), b = Channel.generate()
        #expect(a != b)
        #expect(a.topic.hasPrefix("kufi-"))
        #expect(!a.isGuessable)
        #expect(Channel(string: a.inviteLink) == a)
    }
}

@Suite struct HelloByeTests {
    @Test func roundTrip() {
        for kind in [KufiMessage.Kind.hello, .bye] {
            let message = KufiMessage(kind: kind, requestID: "m1", senderID: "s1", senderName: "Alex")
            #expect(KufiMessage.decode(message.encoded()) == message)
        }
    }

    @Test func unknownKindsAreIgnored() {
        #expect(KufiMessage.decode(#"{"app":"kufi","version":1,"kind":"wave","requestID":"r","senderID":"s","senderName":"n"}"#) == nil)
    }
}

@Suite struct ContactTests {
    let channel = Channel(string: "https://ntfy.sh/kufi-abcdefghijklmnopqrstuv")!

    @Test func codableRoundTrip() throws {
        let contact = Contact(channel: channel, name: "Alex", peerID: "p1", status: .connected,
                              addedAt: Date(timeIntervalSince1970: 1_700_000_000),
                              lastCoffeeAt: Date(timeIntervalSince1970: 1_700_000_500))
        let decoded = try #require(Contact.decodeList(Contact.encodeList([contact])))
        #expect(decoded == [contact])
    }

    @Test func storesChannelAsInviteLink() throws {
        let json = String(decoding: try JSONEncoder().encode([channel]), as: UTF8.self)
        #expect(json == #"["https:\/\/ntfy.sh\/kufi-abcdefghijklmnopqrstuv"]"#)
    }

    @Test func migratesLegacyChannel() {
        let contact = Contact.migrated(from: channel)
        #expect(contact.channel == channel)
        #expect(contact.status == .connected)
        #expect(contact.canAsk)
        #expect(contact.displayName == Contact.placeholderName)
    }

    @Test func learnsFromMessages() {
        var contact = Contact(channel: channel)
        #expect(!contact.canAsk)

        let hello = KufiMessage(kind: .hello, requestID: "m1", senderID: "bob", senderName: " Bob ")
        let first = contact.learn(from: hello)
        #expect(first)
        #expect(contact.status == .connected)
        #expect(contact.displayName == "Bob")
        #expect(contact.peerID == "bob")

        // Same peer again (e.g. after renaming): not new, so no hello back.
        let renamed = KufiMessage(kind: .hello, requestID: "m2", senderID: "bob", senderName: "Robert")
        let again = contact.learn(from: renamed)
        #expect(!again)
        #expect(contact.name == "Robert")

        // An empty name doesn't wipe the one we know.
        let request = KufiMessage(kind: .request, requestID: "r1", senderID: "bob", senderName: "")
        contact.learn(from: request)
        #expect(contact.name == "Robert")

        let bye = KufiMessage(kind: .bye, requestID: "m3", senderID: "bob", senderName: "Robert")
        contact.learn(from: bye)
        #expect(contact.status == .removedByPeer)
        #expect(!contact.canAsk)
    }
}

@Suite struct SubscriptionTests {
    @Test func groupsTopicsByServer() throws {
        let channels = [
            Channel(string: "https://ntfy.sh/kufi-b")!,
            Channel(string: "https://ntfy.example.com/kufi-c")!,
            Channel(string: "https://ntfy.sh/kufi-a")!,
            Channel(string: "https://ntfy.sh/kufi-a")!,
        ]
        let subscriptions = Subscription.group(channels)
        #expect(subscriptions.count == 2)
        let ntfy = try #require(subscriptions.first { $0.server.host() == "ntfy.sh" })
        #expect(ntfy.topics == ["kufi-a", "kufi-b"])
        #expect(ntfy.url.absoluteString == "https://ntfy.sh/kufi-a,kufi-b/json")
        #expect(ntfy.channel(forTopic: "kufi-b") == channels[0])
        #expect(ntfy.channel(forTopic: "kufi-c") == nil)
        #expect(ntfy.channel(forTopic: nil) == nil)
    }

    @Test func selfHostedSubPath() throws {
        let channel = try #require(Channel(string: "http://192.168.1.5:8080/ntfy/coffee"))
        let subscription = try #require(Subscription.group([channel]).first)
        #expect(subscription.url.absoluteString == "http://192.168.1.5:8080/ntfy/coffee/json")
        #expect(subscription.channel(forTopic: "coffee") == channel)
    }

    @Test func noChannelsNoSubscriptions() {
        #expect(Subscription.group([]).isEmpty)
    }
}
