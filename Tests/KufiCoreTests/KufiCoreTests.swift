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
