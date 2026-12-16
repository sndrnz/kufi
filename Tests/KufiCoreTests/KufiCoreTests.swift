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

@Suite struct NewMessageKindTests {
    @Test func roundTrip() {
        for kind in [KufiMessage.Kind.add, .hello, .bye] {
            let message = KufiMessage(kind: kind, requestID: "m1", senderID: "s1", senderName: "Alex",
                                      publicKey: kind == .add ? "abc" : nil)
            #expect(KufiMessage.decode(message.encoded()) == message)
        }
    }

    @Test func omitsMissingPublicKey() {
        let message = KufiMessage(kind: .request, requestID: "r", senderID: "s", senderName: "n")
        #expect(!message.encoded().contains("publicKey"))
    }

    @Test func unknownKindsAreIgnored() {
        #expect(KufiMessage.decode(#"{"app":"kufi","version":1,"kind":"wave","requestID":"r","senderID":"s","senderName":"n"}"#) == nil)
    }
}

@Suite struct IdentityTests {
    @Test func bothSidesFindTheSamePairChannel() throws {
        let alice = Identity(), bob = Identity()
        let server = Channel.defaultServer
        let fromAlice = try #require(alice.pairChannel(with: bob.publicKey, server: server))
        let fromBob = try #require(bob.pairChannel(with: alice.publicKey, server: server))
        #expect(fromAlice == fromBob)
        #expect(Channel.isValidTopic(fromAlice.topic))
        #expect(!fromAlice.isGuessable)

        let carol = Identity()
        #expect(alice.pairChannel(with: carol.publicKey, server: server) != fromAlice)
    }

    @Test func rejectsInvalidPeerKeys() {
        #expect(Identity().pairChannel(with: Data([1, 2, 3]), server: Channel.defaultServer) == nil)
    }

    @Test func survivesStorage() throws {
        let identity = Identity()
        let restored = try #require(Identity(rawRepresentation: identity.rawRepresentation))
        #expect(restored.publicKey == identity.publicKey)
        #expect(restored.homeChannel() == identity.homeChannel())
    }

    @Test func homeChannelIsAValidTopic() {
        let channel = Identity().homeChannel()
        #expect(Channel.isValidTopic(channel.topic))
        #expect(channel.topic.count == 48)
    }
}

@Suite struct BuddyLinkTests {
    @Test func roundTripWithName() throws {
        let identity = Identity()
        let link = BuddyLink(identity: identity, name: " Zoë Müller ")
        #expect(link.name == "Zoë Müller")
        #expect(link.link.hasPrefix("https://ntfy.sh/kufi-"))
        let parsed = try #require(BuddyLink(string: "  \(link.link)\n"))
        #expect(parsed == link)
        #expect(parsed.publicKey == identity.publicKey)
        #expect(parsed.channel == identity.homeChannel())
    }

    @Test func nameIsOptional() throws {
        let link = BuddyLink(identity: Identity(), name: "  ")
        #expect(link.name == nil)
        #expect(!link.link.contains("?"))
        #expect(try #require(BuddyLink(string: link.link)).name == nil)
    }

    @Test func parsesWithoutScheme() throws {
        let link = BuddyLink(identity: Identity(), name: "Alex")
        let withoutScheme = link.link.replacingOccurrences(of: "https://", with: "")
        #expect(try #require(BuddyLink(string: withoutScheme)) == link)
    }

    @Test func selfHostedServer() throws {
        let server = URL(string: "http://192.168.1.5:8080/ntfy")!
        let link = BuddyLink(identity: Identity(), server: server, name: "Alex")
        let parsed = try #require(BuddyLink(string: link.link))
        #expect(parsed.channel.server == server)
    }

    @Test func rejectsOtherLinks() {
        // An old shared-channel link (random topic, no key).
        #expect(BuddyLink(string: "https://ntfy.sh/kufi-7MAhGa0l2pwl5zt1LSAjcv") == nil)
        #expect(BuddyLink(string: "https://ntfy.sh/something") == nil)
        #expect(BuddyLink(string: "hello") == nil)
        #expect(BuddyLink(string: "") == nil)
    }
}

@Suite struct BuddyTests {
    let channel = Channel(string: "https://ntfy.sh/kufi-abcdefghijklmnopqrstuv")!

    @Test func codableRoundTrip() throws {
        let buddy = Buddy(channel: channel, name: "Alex", peerID: "p1", peerKey: Data([1, 2]),
                          origin: .theyAdded, addedAt: Date(timeIntervalSince1970: 1_700_000_000),
                          lastCoffeeAt: Date(timeIntervalSince1970: 1_700_000_500))
        let decoded = try #require(Buddy.decodeList(Buddy.encodeList([buddy])))
        #expect(decoded == [buddy])
    }

    @Test func storesChannelAsInviteLink() throws {
        let json = String(decoding: try JSONEncoder().encode([channel]), as: UTF8.self)
        #expect(json == #"["https:\/\/ntfy.sh\/kufi-abcdefghijklmnopqrstuv"]"#)
    }

    @Test func migratesLegacyChannel() {
        let buddy = Buddy.migrated(from: channel)
        #expect(buddy.channel == channel)
        #expect(buddy.origin == .migrated)
        #expect(buddy.displayName == Buddy.placeholderName)
    }

    @Test func learnsFromMessages() {
        var buddy = Buddy(channel: channel, origin: .youAdded)

        let hello = KufiMessage(kind: .hello, requestID: "m1", senderID: "bob", senderName: " Bob ")
        let first = buddy.learn(from: hello)
        #expect(first)
        #expect(buddy.displayName == "Bob")
        #expect(buddy.peerID == "bob")

        // Same peer again (e.g. after renaming): not new, so no hello back.
        let renamed = KufiMessage(kind: .hello, requestID: "m2", senderID: "bob", senderName: "Robert")
        let again = buddy.learn(from: renamed)
        #expect(!again)
        #expect(buddy.name == "Robert")

        // An empty name doesn't wipe the one we know.
        let request = KufiMessage(kind: .request, requestID: "r1", senderID: "bob", senderName: "")
        buddy.learn(from: request)
        #expect(buddy.name == "Robert")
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

@Suite struct CoffeeHistoryTests {
    let alex = UUID()
    let sam = UUID()

    func event(_ kind: CoffeeEvent.Kind, _ buddyID: UUID?, at seconds: TimeInterval) -> CoffeeEvent {
        CoffeeEvent(kind: kind, buddyID: buddyID, buddyName: "Name",
                    date: Date(timeIntervalSince1970: 1_700_000_000 + seconds))
    }

    @Test func keepsNewestFirst() {
        var history = CoffeeHistory()
        history.record(event(.theyAdded, alex, at: 0))
        history.record(event(.noAnswer, alex, at: 20))
        history.record(event(.theyCancelled, sam, at: 10))
        #expect(history.events.map(\.kind) == [.noAnswer, .theyCancelled, .theyAdded])
        #expect(history.recent(2).map(\.kind) == [.noAnswer, .theyCancelled])
    }

    @Test func filtersByBuddy() {
        var history = CoffeeHistory()
        history.record(event(.theyAnswered(.onMyWay), alex, at: 0))
        history.record(event(.youAnswered(.missed), sam, at: 1))
        history.record(event(.youAnswered(.fiveMinutes), alex, at: 2))
        #expect(history.events(with: alex).map(\.kind) == [.youAnswered(.fiveMinutes), .theyAnswered(.onMyWay)])
        #expect(history.events(with: alex).count(where: \.isCoffee) == 2)
        #expect(history.events(with: sam).count(where: \.isCoffee) == 0)
    }

    @Test func codableRoundTrip() throws {
        var history = CoffeeHistory()
        for (index, kind) in [CoffeeEvent.Kind.youAsked, .youCancelled, .theyAdded, .theyRemoved,
                              .theyAnswered(.cantRightNow), .noAnswer, .theyCancelled,
                              .youAnswered(.snoozed)].enumerated() {
            history.record(event(kind, index.isMultiple(of: 2) ? alex : nil, at: Double(index)))
        }
        #expect(try #require(CoffeeHistory.decode(history.encoded())) == history)
    }

    @Test func skipsUnknownEntries() throws {
        var history = CoffeeHistory()
        history.record(event(.noAnswer, alex, at: 0))
        var json = try #require(String(data: history.encoded(), encoding: .utf8))
        // An entry from a newer Kufi with a kind this version doesn't know.
        json = json.replacingOccurrences(
            of: "[", with: #"[{"id":"\#(UUID())","kind":{"somethingNew":{}},"buddyName":"X","date":0},"#,
            options: .anchored)
        let decoded = try #require(CoffeeHistory.decode(Data(json.utf8)))
        #expect(decoded == history)
    }

    @Test func reassignsToNewBuddy() {
        let newAlex = UUID()
        var history = CoffeeHistory()
        history.record(event(.theyAnswered(.onMyWay), alex, at: 0))
        history.record(event(.noAnswer, sam, at: 1))
        history.reassign(from: alex, to: newAlex)
        #expect(history.events(with: alex).isEmpty)
        #expect(history.events(with: newAlex).count == 1)
        #expect(history.events(with: sam).count == 1)
    }

    @Test func dropsOldestBeyondLimit() {
        var history = CoffeeHistory()
        for index in 0..<(CoffeeHistory.limit + 3) {
            history.record(event(.noAnswer, alex, at: Double(index)))
        }
        #expect(history.events.count == CoffeeHistory.limit)
        #expect(history.events.last?.date == Date(timeIntervalSince1970: 1_700_000_003))
    }
}
