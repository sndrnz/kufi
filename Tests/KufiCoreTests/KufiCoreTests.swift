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
                          lastCoffeeAt: Date(timeIntervalSince1970: 1_700_000_500), color: "matcha")
        let decoded = try #require(Buddy.decodeList(Buddy.encodeList([buddy])))
        #expect(decoded == [buddy])
    }

    @Test func readsBuddiesFromBeforeColors() throws {
        let json = """
        [{"id":"6F0D6A5E-0B0B-4F0E-9D43-0C2B1B6B7A11","channel":"https://ntfy.sh/kufi-abcdefghijklmnopqrstuv",
          "name":"Alex","origin":"youAdded","addedAt":700000000}]
        """
        let buddy = try #require(Buddy.decodeList(Data(json.utf8))?.first)
        #expect(buddy.name == "Alex")
        #expect(buddy.color == nil)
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

        // What they send doesn't touch the color you picked.
        buddy.color = "ube"
        buddy.learn(from: renamed)
        #expect(buddy.color == "ube")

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
                              .youAnswered(.snoozed), .youCalledOff, .theyCalledOff].enumerated() {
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

@Suite struct AppVersionTests {
    @Test func parsesReleases() throws {
        #expect(AppVersion("0.2.0")?.components == [0, 2, 0])
        #expect(AppVersion("v1.10.3")?.components == [1, 10, 3])
        #expect(AppVersion("2") == AppVersion("2.0.0"))
        #expect(AppVersion("v0.2")?.description == "0.2")
    }

    @Test func rejectsDevelopmentBuilds() {
        for text in ["0.1.1-3-gabc1234", "0.0.0-dev", "abc1234", "", "1..2", "1.2.3.4", "1.2.x", "١.٢.٣"] {
            #expect(AppVersion(text) == nil, "\(text)")
        }
    }

    @Test func comparesNumerically() throws {
        let versions = ["0.10.0", "0.2.0", "1.0.0", "0.2.1", "0.9"].compactMap(AppVersion.init)
        #expect(versions.sorted().map(\.description) == ["0.2.0", "0.2.1", "0.9", "0.10.0", "1.0.0"])
    }
}

@Suite struct ReleaseNotesTests {
    static let markdown = """
        # Changelog

        Intro text, ignored.
        - Not in a section either.

        ## Unreleased

        - Coming soon.

        ## 0.3.0
        - A **bold** feature
          that continues here.
        * Another one.
        ### Fixed
        - Under a subheading.
        Plain text is ignored.

        ## 0.2.0

        ## Next
        ## 0.1.0
        - First release.
        """

    @Test func parsesSections() throws {
        let notes = ReleaseNotes.parse(Self.markdown)
        #expect(notes.releases.map(\.id) == ["unreleased", "0.3.0", "0.2.0", "0.1.0"])
        #expect(notes.invalidHeadings == ["Next"])
        #expect(notes.releases[0].items == ["Coming soon."])
        let release = try #require(notes.release(AppVersion("0.3.0")!))
        #expect(release.items == ["A **bold** feature that continues here.", "Another one.", "Under a subheading."])
        #expect(notes.release(AppVersion("0.2.0")!)?.items == [])
    }

    @Test func showsReleasesUpToTheRunningVersion() {
        let notes = ReleaseNotes.parse(Self.markdown)
        // Empty sections are skipped.
        #expect(notes.shown(for: AppVersion("0.2.5"), limit: 5).map(\.id) == ["0.1.0"])
        #expect(notes.shown(for: AppVersion("0.3.0"), limit: 5).map(\.id) == ["0.3.0", "0.1.0"])
        #expect(notes.shown(for: AppVersion("0.3.0"), limit: 1).map(\.id) == ["0.3.0"])
        // Development builds preview "Unreleased" too.
        #expect(notes.shown(for: nil, limit: 5).map(\.id) == ["unreleased", "0.3.0", "0.1.0"])
    }

    @Test func findsUnseenReleases() {
        let notes = ReleaseNotes.parse(Self.markdown)
        let current = AppVersion("0.3.0")!
        #expect(notes.unseen(since: nil, upTo: current).map(\.id) == ["0.3.0", "0.1.0"])
        #expect(notes.unseen(since: AppVersion("0.1.0"), upTo: current).map(\.id) == ["0.3.0"])
        #expect(notes.unseen(since: current, upTo: current).isEmpty)
        // An update without notes of its own, or a downgrade, shows nothing.
        #expect(notes.unseen(since: AppVersion("0.1.0"), upTo: AppVersion("0.2.0")!).isEmpty)
        #expect(notes.unseen(since: AppVersion("0.4.0"), upTo: current).isEmpty)
    }

    /// The real CHANGELOG.md, which the app bundles and the release workflow reads.
    @Test func changelogIsValid() throws {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "CHANGELOG.md")
        let markdown = try String(contentsOf: url, encoding: .utf8)
        let notes = ReleaseNotes.parse(markdown)

        #expect(notes.invalidHeadings.isEmpty, "Headings must be \"Unreleased\" or a version like 0.2.0")
        // scripts/release-notes.sh matches the heading literally, so no "v" and all three parts.
        for line in markdown.components(separatedBy: .newlines) where line.hasPrefix("## ") {
            let heading = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
            #expect(heading == "Unreleased" || heading.wholeMatch(of: /\d+\.\d+\.\d+/) != nil, "\(heading)")
        }
        #expect(notes.releases.filter { $0.version == nil }.count <= 1)
        #expect(notes.releases.first?.version == nil || !notes.releases.dropFirst().contains { $0.version == nil },
                "\"Unreleased\" goes first")
        let versions = notes.releases.compactMap(\.version)
        #expect(versions == versions.sorted(by: >), "Versions go newest first, each once")
        #expect(Set(versions).count == versions.count)
        for release in notes.releases where release.version != nil {
            #expect(!release.items.isEmpty, "\(release.id) has no notes")
        }
    }
}

@Suite struct UpdateCheckTests {
    /// Shaped like a release from the release workflow: the CHANGELOG.md section first, then
    /// GitHub's generated list (GitHub sends the body with CRLF line endings).
    static func response(tag: String = "v0.3.0", url: String = "https://github.com/sndrnz/kufi/releases/tag/v0.3.0",
                         body: String, draft: Bool = false, prerelease: Bool = false) -> Data {
        let object: [String: Any] = ["tag_name": tag, "html_url": url, "body": body,
                                     "draft": draft, "prerelease": prerelease, "id": 1]
        return try! JSONSerialization.data(withJSONObject: object)
    }

    static let body = [
        "## What's New", "",
        "- **Update hints.** Kufi tells you", "  when a new version is out.",
        "- A [link](https://example.com).", "",
        "## What's Changed",
        "* feat: check for updates by @sndrnz in https://github.com/sndrnz/kufi/pull/11", "",
        "**Full Changelog**: https://github.com/sndrnz/kufi/compare/v0.2.0...v0.3.0",
    ].joined(separator: "\r\n")

    @Test func parsesRelease() throws {
        let release = try #require(LatestRelease.parse(Self.response(body: Self.body)))
        #expect(release.version == AppVersion("0.3.0"))
        #expect(release.url.absoluteString == "https://github.com/sndrnz/kufi/releases/tag/v0.3.0")
        #expect(release.notes == ["**Update hints.** Kufi tells you when a new version is out.",
                                  "A [link](https://example.com)."])
    }

    @Test func releasesWithoutWhatsNewHaveNoNotes() throws {
        // Like v0.1.1, from before the release workflow added the CHANGELOG.md section.
        let body = "## What's Changed\n* fix: something by @sndrnz in https://github.com/sndrnz/kufi/pull/6\n"
        let release = try #require(LatestRelease.parse(Self.response(body: body)))
        #expect(release.notes.isEmpty)
        #expect(LatestRelease.whatsNew(in: "").isEmpty)
        // Curly apostrophe, different case.
        #expect(LatestRelease.whatsNew(in: "## What’s new\n- Yes.") == ["Yes."])
    }

    @Test func rejectsOtherReleases() {
        #expect(LatestRelease.parse(Self.response(tag: "nightly", body: "")) == nil)
        #expect(LatestRelease.parse(Self.response(body: "", draft: true)) == nil)
        #expect(LatestRelease.parse(Self.response(body: "", prerelease: true)) == nil)
        #expect(LatestRelease.parse(Data(#"{"message":"API rate limit exceeded"}"#.utf8)) == nil)
        #expect(LatestRelease.parse(Data("not json".utf8)) == nil)
    }

    @Test func fallsBackToTheReleasesPage() throws {
        let release = try #require(LatestRelease.parse(Self.response(url: "javascript:alert(1)", body: "")))
        #expect(release.url == UpdateCheck.releasesPage)
    }

    @Test func checksOnceADay() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        func ago(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }
        #expect(UpdateCheck.isDue(lastSuccess: nil, lastAttempt: nil, now: now))
        #expect(!UpdateCheck.isDue(lastSuccess: ago(23), lastAttempt: ago(23), now: now))
        #expect(UpdateCheck.isDue(lastSuccess: ago(24), lastAttempt: ago(24), now: now))
        // A failed check is retried after an hour, not right away.
        #expect(!UpdateCheck.isDue(lastSuccess: nil, lastAttempt: ago(0.5), now: now))
        #expect(UpdateCheck.isDue(lastSuccess: nil, lastAttempt: ago(1), now: now))
        #expect(!UpdateCheck.isDue(lastSuccess: ago(30), lastAttempt: ago(0.5), now: now))
    }

    @Test func showsHintForNewerVersionsUntilDismissed() {
        let latest = LatestRelease(version: AppVersion("0.3.0")!, url: UpdateCheck.releasesPage, notes: [])
        func shows(current: String?, dismissed: String? = nil) -> Bool {
            UpdateCheck.showsHint(for: latest, current: current.flatMap(AppVersion.init),
                                  dismissed: dismissed.flatMap(AppVersion.init))
        }
        #expect(shows(current: "0.2.0"))
        #expect(shows(current: "0.2.9", dismissed: "0.2.5"))
        #expect(!shows(current: "0.3.0"))
        #expect(!shows(current: "0.4.0"))
        #expect(!shows(current: nil), "Development builds")
        #expect(!shows(current: "0.2.0", dismissed: "0.3.0"))
        #expect(!UpdateCheck.isNewer(latest, than: nil))
    }
}

@Suite struct HomebrewTests {
    @Test func findsTheBrewThatInstalledKufi() {
        let intel: Set = ["/usr/local/bin/brew", "/usr/local/Caskroom/kufi"]
        #expect(Homebrew.brew(fileExists: intel.contains) == "/usr/local/bin/brew")
        let both: Set = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew", "/usr/local/Caskroom/kufi"]
        #expect(Homebrew.brew(fileExists: both.contains) == "/usr/local/bin/brew")
        // Homebrew is there, but Kufi was built from source.
        #expect(Homebrew.brew(fileExists: ["/opt/homebrew/bin/brew"].contains) == nil)
    }

    @Test func readsOutdated() {
        #expect(Homebrew.isOutdated("kufi\n"))
        #expect(Homebrew.isOutdated("sndrnz/tap/kufi\n"))
        #expect(!Homebrew.isOutdated(""))
        #expect(!Homebrew.isOutdated("kufi-pro\n"))
    }

    @Test func readsStatus() {
        #expect(Homebrew.succeeded(status: nil) == nil)
        #expect(Homebrew.succeeded(status: "0\n") == true)
        #expect(Homebrew.succeeded(status: "1\n") == false)
        #expect(Homebrew.succeeded(status: "") == false)
    }
}

@Suite struct MeetupTests {
    let answeredAt = Date(timeIntervalSince1970: 1_700_000_000)

    func meetup(delay: TimeInterval = Meetup.delay) -> Meetup {
        Meetup(requestID: "r", buddyID: UUID(), youAsked: true, answeredAt: answeredAt, delay: delay)
    }

    @Test func isFiveMinutesAfterTheAnswer() {
        #expect(meetup().at == answeredAt.addingTimeInterval(5 * 60))
        #expect(meetup(delay: 3).at == answeredAt.addingTimeInterval(3))
    }

    @Test func countsDownThenIsDueThenStale() {
        let meetup = meetup()
        #expect(meetup.state(at: answeredAt) == .upcoming)
        #expect(meetup.state(at: meetup.at.addingTimeInterval(-1)) == .upcoming)
        #expect(meetup.state(at: meetup.at) == .due)
        #expect(meetup.state(at: meetup.at.addingTimeInterval(Meetup.grace)) == .due)
        #expect(meetup.state(at: meetup.at.addingTimeInterval(Meetup.grace + 1)) == .stale)
    }

    @Test func secondsLeftRoundUp() {
        let meetup = meetup()
        #expect(meetup.secondsLeft(at: answeredAt) == 300)
        #expect(meetup.secondsLeft(at: answeredAt.addingTimeInterval(0.5)) == 300)
        #expect(meetup.secondsLeft(at: answeredAt.addingTimeInterval(1)) == 299)
        #expect(meetup.secondsLeft(at: meetup.at.addingTimeInterval(-0.1)) == 1)
        #expect(meetup.secondsLeft(at: meetup.at) == nil)
    }

    @Test func secondsLeftNeverExceedTheCountdown() {
        // This Mac's clock is 10 seconds behind ntfy's.
        #expect(meetup().secondsLeft(at: answeredAt.addingTimeInterval(-10)) == 300)
    }
}

@Suite struct CountdownFormatTests {
    /// Every text shown during a countdown from 5 minutes, in order.
    func shown(_ format: CountdownFormat) -> [String] {
        var texts: [String] = []
        var seconds = 300
        while seconds > 0 {
            texts.append(format.text(secondsLeft: seconds))
            seconds = format.nextChange(after: seconds)
        }
        return texts
    }

    @Test func minutes() {
        #expect(shown(.minutes) == ["5m", "4m", "3m", "2m", "1m"])
        #expect(CountdownFormat.minutes.text(secondsLeft: 241) == "5m")
        #expect(CountdownFormat.minutes.text(secondsLeft: 240) == "4m")
        #expect(CountdownFormat.minutes.text(secondsLeft: 1) == "1m")
    }

    @Test func seconds() {
        #expect(shown(.seconds).count == 300)
        #expect(CountdownFormat.seconds.text(secondsLeft: 300) == "05:00")
        #expect(CountdownFormat.seconds.text(secondsLeft: 290) == "04:50")
        #expect(CountdownFormat.seconds.text(secondsLeft: 9) == "00:09")
    }

    @Test func hybridSwitchesToSecondsInTheLastMinute() {
        #expect(shown(.hybrid) == ["5m", "4m", "3m", "2m"] + (1...60).reversed().map { "\($0)s" })
        #expect(CountdownFormat.hybrid.text(secondsLeft: 61) == "2m")
        #expect(CountdownFormat.hybrid.text(secondsLeft: 40) == "40s")
    }

    /// The text must not change between two updates.
    @Test(arguments: CountdownFormat.allCases) func textIsStableUntilTheNextChange(format: CountdownFormat) {
        for seconds in 1...300 {
            let next = format.nextChange(after: seconds)
            #expect(next < seconds)
            for between in (next + 1)...seconds {
                #expect(format.text(secondsLeft: between) == format.text(secondsLeft: seconds))
            }
        }
    }
}
