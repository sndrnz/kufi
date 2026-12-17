#if DEBUG
import AppKit
import KufiCore

/// End-to-end check of adding, asking and removing buddies with throwaway identities in
/// one process (popups muted), then exits. It sends a lot of messages, so run it against a
/// local ntfy server rather than ntfy.sh (whose rate limit would also hit your real Kufi):
///
///     docker run --rm -d --name kufi-ntfy -p 127.0.0.1:8099:80 \
///         -e NTFY_VISITOR_REQUEST_LIMIT_BURST=10000 -e NTFY_VISITOR_SUBSCRIPTION_LIMIT=1000 \
///         binwiederhier/ntfy serve
///     KUFI_SELFTEST=1 KUFI_SELFTEST_SERVER=http://127.0.0.1:8099 swift run Kufi
///
/// Everything happens on fresh random topics; your own settings and buddies aren't touched.
@MainActor
enum DebugSelfTest {
    static func runIfRequested() {
        let environment = ProcessInfo.processInfo.environment
        guard environment["KUFI_SELFTEST"] != nil else { return }
        server = environment["KUFI_SELFTEST_SERVER"].flatMap(URL.init(string:)) ?? Channel.defaultServer
        print("Self-test against \(server.absoluteString)")
        _ = NSApplication.shared

        var finished = false
        var failures = 0
        Task { @MainActor in
            failures = await run()
            finished = true
        }
        while !finished {
            RunLoop.current.run(until: .now.addingTimeInterval(0.05))
        }
        print(failures == 0 ? "\nAll checks passed" : "\n\(failures) check(s) failed")
        exit(failures == 0 ? 0 : 1)
    }

    private static var server = Channel.defaultServer

    /// - Parameter fresh: start with empty settings; otherwise reopen the stored ones
    ///   (like relaunching the app).
    private static func makeModel(_ name: String, fresh: Bool = true, legacyChannel: Channel? = nil) -> CoffeeModel {
        let suite = "kufi-selftest-\(name.lowercased())"
        let defaults = UserDefaults(suiteName: suite)!
        if fresh {
            defaults.removePersistentDomain(forName: suite)
            defaults.set(name, forKey: "name")
            defaults.set(server.absoluteString, forKey: "server")
        }
        if let legacyChannel {
            // Settings as the single-channel version left them.
            defaults.set(legacyChannel.inviteLink, forKey: "channel")
            defaults.set(UUID().uuidString, forKey: "clientID")
        }
        let model = CoffeeModel(settings: AppSettings(defaults: defaults))
        model.debugMutePopups()
        return model
    }

    private static func run() async -> Int {
        var failures = 0
        func check(_ condition: Bool, _ label: String) {
            print(condition ? "✔ \(label)" : "✘ \(label)")
            if !condition { failures += 1 }
        }
        func waitFor(_ label: String, timeout: TimeInterval = 20, _ condition: () -> Bool) async {
            let deadline = Date.now.addingTimeInterval(timeout)
            while !condition() && Date.now < deadline {
                try? await Task.sleep(for: .milliseconds(100))
            }
            check(condition(), label)
        }
        func addError(_ model: CoffeeModel, _ link: String) async -> CoffeeModel.AddError? {
            do {
                try await model.addBuddy(link: link)
                return nil
            } catch {
                print("  (\(error.localizedDescription))")
                return error as? CoffeeModel.AddError
            }
        }

        let alice = makeModel("Alice")
        let bob = makeModel("Bob")
        alice.start()
        bob.start()
        await waitFor("both connected") { alice.client.state == .connected && bob.client.state == .connected }

        // Bob pastes Alice's link.
        let aliceLink = alice.settings.buddyLink.link
        check(await addError(bob, aliceLink) == nil, "Bob adds Alice")
        check(bob.buddies.first?.displayName == "Alice", "Bob sees Alice's name right away (from the link)")
        await waitFor("Alice's Kufi added Bob automatically") { alice.buddies.first?.displayName == "Bob" }
        await waitFor("Bob heard Alice's hello") { bob.buddies.first?.peerID != nil }
        check(alice.buddies.first?.channel == bob.buddies.first?.channel, "both use the same private channel")
        check(alice.buddies.first?.channel != alice.settings.homeChannel, "private channel isn't Alice's link")
        check(alice.buddies.first?.origin == .theyAdded && bob.buddies.first?.origin == .youAdded, "origins")

        // Errors.
        if case .alreadyAdded = await addError(bob, aliceLink) { check(true, "adding twice is refused") }
        else { check(false, "adding twice is refused") }
        if case .ownLink = await addError(bob, bob.settings.buddyLink.link) { check(true, "own link is refused") }
        else { check(false, "own link is refused") }
        if case .oldLink = await addError(bob, Channel.generate().inviteLink) { check(true, "old-style link is explained") }
        else { check(false, "old-style link is explained") }
        if case .invalidLink = await addError(bob, "hello there") { check(true, "garbage is refused") }
        else { check(false, "garbage is refused") }

        // Bob asks, Alice says yes.
        guard let aliceID = bob.buddies.first?.id else { return failures + 1 }
        bob.askForCoffee(aliceID)
        check(bob.pending[aliceID] != nil, "Bob is waiting for Alice")
        await waitFor("Alice got the request") { alice.debugHasIncomingRequest }
        alice.debugAnswerIncoming(with: .onMyWay)
        await waitFor("Bob got Alice's answer") { bob.pending.isEmpty }
        check(bob.buddies.first?.lastCoffeeAt != nil, "Bob's last coffee with Alice is recorded")
        check(alice.buddies.first.map { alice.history(with: $0.id) }?.first?.kind == .youAnswered(.onMyWay),
              "Alice's history says she answered")
        check(bob.recentActivity.map(\.kind).prefix(2) == [.theyAnswered(.onMyWay), .youAsked],
              "Bob's recent activity shows his request and Alice's answer")

        // Alice removes Bob; Bob's Kufi drops her too.
        guard let bobID = alice.buddies.first?.id else { return failures + 1 }
        alice.removeBuddy(bobID)
        check(alice.buddies.isEmpty, "Alice removed Bob")
        await waitFor("Bob's Kufi removed Alice") { bob.buddies.isEmpty }

        // They can become buddies again.
        check(await addError(bob, aliceLink) == nil, "Bob adds Alice again")
        await waitFor("Alice's Kufi added Bob again") { alice.buddies.count == 1 }
        try? await Task.sleep(for: .seconds(3))
        check(alice.buddies.count == 1 && bob.buddies.count == 1, "still buddies a few seconds later")

        // Alice relaunches: catching up replays the old add/bye, which must change nothing.
        alice.client.stop()
        let alice2 = makeModel("Alice", fresh: false)
        alice2.start()
        await waitFor("relaunched Alice is connected") { alice2.client.state == .connected }
        try? await Task.sleep(for: .seconds(3))
        check(alice2.buddies.map(\.displayName) == ["Bob"], "relaunched Alice still has exactly Bob")
        check(alice2.recentActivity.map(\.kind).contains(.youAnswered(.onMyWay)),
              "relaunched Alice still has her recent activity")
        check(bob.buddies.count == 1, "Bob still has Alice")
        guard let alice2BobID = alice2.buddies.first?.id,
              let bobAliceID = bob.buddies.first?.id
        else { return failures + 1 }

        // "In 5 min" (3 s here): both count down and get the popup.
        alice2.meetupDelay = 3
        bob.meetupDelay = 3
        alice2.askForCoffee(alice2BobID)
        await waitFor("Bob got a request from relaunched Alice") { bob.debugHasIncomingRequest }
        bob.debugAnswerIncoming(with: .fiveMinutes)
        check(bob.meetups[bobAliceID] != nil, "Bob counts down to coffee with Alice")
        await waitFor("relaunched Alice got Bob's answer") { alice2.pending.isEmpty }
        check(alice2.meetups[alice2BobID] != nil, "Alice counts down to coffee with Bob")
        await waitFor("both got the time-for-coffee popup", timeout: 10) {
            alice2.debugMeetupsShown == 1 && bob.debugMeetupsShown == 1
        }
        check(alice2.meetups.isEmpty && bob.meetups.isEmpty, "the countdowns are over")

        // "In 5 min" again, but Bob calls it off: Alice's countdown stops too.
        alice2.meetupDelay = 63
        bob.meetupDelay = 63
        alice2.askForCoffee(alice2BobID)
        await waitFor("Bob got another request") { bob.debugHasIncomingRequest }
        bob.debugAnswerIncoming(with: .fiveMinutes)
        await waitFor("Alice counts down again") { alice2.meetups[alice2BobID] != nil }
        check(alice2.countdownText == "2m" && bob.countdownText == "2m", "both menu bar icons show 2 minutes")
        await waitFor("both menu bar icons count the last minute in seconds", timeout: 10) {
            alice2.countdownText?.hasSuffix("s") == true && bob.countdownText?.hasSuffix("s") == true
        }
        bob.callOffMeetup(bobAliceID)
        check(bob.meetups.isEmpty, "Bob called off the coffee")
        await waitFor("Alice's countdown was called off") { alice2.meetups.isEmpty }
        check(alice2.countdownText == nil && bob.countdownText == nil, "the menu bar icons are back to normal")
        check(alice2.history(with: alice2BobID).first?.kind == .theyCalledOff, "Alice's history says Bob called it off")
        check(bob.history(with: bobAliceID).first?.kind == .youCalledOff, "Bob's history says he called it off")
        check(alice2.debugMeetupsShown == 1 && bob.debugMeetupsShown == 1, "no popup for the called-off coffee")

        // Bob adds Carol while Carol's Kufi isn't running; she gets him when it starts.
        let carol = makeModel("Carol")
        let carolLink = carol.settings.buddyLink.link
        check(await addError(bob, carolLink) == nil, "Bob adds Carol while she's offline")
        try? await Task.sleep(for: .seconds(2))
        carol.start()
        await waitFor("Carol's Kufi added Bob when it started") { carol.buddies.first?.displayName == "Bob" }
        await waitFor("Bob learned Carol's name") { bob.buddies.contains { $0.peerID != nil && $0.displayName == "Carol" } }

        // Upgrading from the single shared channel: Dave and Erin were paired before.
        let shared = Channel.generate(server: server)
        let dave = makeModel("Dave", legacyChannel: shared)
        let erin = makeModel("Erin", legacyChannel: shared)
        check(dave.buddies.count == 1 && dave.buddies.first?.origin == .migrated, "Dave's old channel became a buddy")
        dave.start()
        erin.start()
        await waitFor("Dave and Erin learned each other's names from the upgrade hello") {
            dave.buddies.first?.displayName == "Erin" && erin.buddies.first?.displayName == "Dave"
        }
        guard let erinID = dave.buddies.first?.id else { return failures + 1 }
        dave.askForCoffee(erinID)
        await waitFor("asking still works on the old channel") { erin.debugHasIncomingRequest }
        erin.debugAnswerIncoming(with: .onMyWay)
        await waitFor("Dave got Erin's answer") { dave.pending.isEmpty }

        // Later Dave pastes Erin's new link: the old entry is replaced, not duplicated.
        check(await addError(dave, erin.settings.buddyLink.link) == nil, "Dave adds Erin by link")
        await waitFor("Erin has one Dave, on the new private channel") {
            erin.buddies.count == 1 && erin.buddies.first?.origin == .theyAdded
        }
        await waitFor("Dave has one Erin, on the new private channel") {
            dave.buddies.count == 1 && dave.buddies.first?.origin == .youAdded
        }
        check(erin.buddies.first?.lastCoffeeAt != nil, "Erin kept the last-coffee date from the old entry")
        if let newDave = erin.buddies.first {
            check(erin.history(with: newDave.id).contains { $0.kind == .youAnswered(.onMyWay) },
                  "Erin's history moved over from the old entry")
        }

        // Clean up the throwaway settings.
        for model in [alice, alice2, bob, carol, dave, erin] { model.client.stop() }
        for name in ["alice", "bob", "carol", "dave", "erin"] {
            UserDefaults.standard.removePersistentDomain(forName: "kufi-selftest-\(name)")
        }
        return failures
    }
}
#endif
