import AppKit
import KufiCore
import Observation

/// The heart of Kufi: manages coffee buddies, sends and receives coffee requests and
/// drives the UI state.
@MainActor
@Observable
final class CoffeeModel {
    /// How long a coffee request stays open before it counts as missed.
    nonisolated static let requestLifetime: TimeInterval = 10 * 60
    /// While a request popup is open, re-play the sound and shake it this often.
    static let nagInterval: TimeInterval = 60

    struct PendingRequest: Equatable {
        let id: String
        let buddyID: Buddy.ID
        let sentAt: Date
        var expiresAt: Date { sentAt.addingTimeInterval(CoffeeModel.requestLifetime) }
    }

    enum AddError: LocalizedError {
        case invalidLink
        case oldLink
        case ownLink
        case alreadyAdded(String)
        case unreachable(String)

        var errorDescription: String? {
            switch self {
            case .invalidLink: "That doesn't look like a Kufi link."
            case .oldLink: "That link is from an older Kufi. Ask them to update and send you their new link."
            case .ownLink: "That's your own link. Send it to someone instead."
            case .alreadyAdded(let name): "\(name) is already your coffee buddy."
            case .unreachable(let reason): "Couldn't reach their Kufi: \(reason)"
            }
        }
    }

    let settings: AppSettings
    let client = NtfyClient()

    /// Our own requests that haven't been answered yet, one per buddy.
    private(set) var pending: [Buddy.ID: PendingRequest] = [:]
    /// Coffees agreed on with "In 5 min" (in either direction), one per buddy. Both sides
    /// get a popup when it's time.
    private(set) var meetups: [Buddy.ID: Meetup] = [:]
    /// Seconds until the next of these coffees, for the menu bar icon. Only updated when
    /// the text there changes (see `CountdownFormat`).
    private var countdownSeconds: Int?
    /// The time left until the next of these coffees, as shown in the menu bar.
    var countdownText: String? { countdownSeconds.map(settings.countdownFormat.text) }
    /// What "In 5 min" means; shorter in the self-test.
    @ObservationIgnored var meetupDelay = Meetup.delay
    /// Set while requests are declined, because of a snooze or quiet hours. Updated when
    /// either starts or ends.
    private(set) var silence: SnoozeSchedule.Silence?
    /// It would be quiet now, but you resumed.
    private(set) var isQuietPeriodSkipped = false
    /// The time for snoozing and quiet hours; shifted in the self-test.
    @ObservationIgnored var now: () -> Date = { .now }
    /// Requests that expired on this Mac without an answer; shown as a badge in the menu bar.
    private(set) var unseenMissed = 0
    /// The selected settings tab, so other places can open the settings on a specific tab.
    var settingsTab: SettingsTab
    /// Goes up whenever something outside of SwiftUI wants the settings window open, as only
    /// SwiftUI can open it (see `KufiApp`).
    private(set) var settingsRequests = 0
    /// The buddy whose history is open in the settings.
    var historyBuddyID: Buddy.ID?
    /// The running version, or `nil` for a development build.
    @ObservationIgnored let version: AppVersion?
    /// What Settings → What's New shows, newest first.
    @ObservationIgnored let releaseNotes: [ReleaseNotes.Release]
    /// Set after an update until its notes were seen; the menu bar panel points to them.
    private(set) var unseenReleaseNotes = false
    let updates: UpdateChecker
    let homebrew = HomebrewUpdater()

    /// A coffee request someone sent us.
    private struct IncomingRequest {
        let message: KufiMessage
        let channel: Channel
        let sentAt: Date
        var expiresAt: Date { sentAt.addingTimeInterval(CoffeeModel.requestLifetime) }
    }

    private struct Incoming {
        let request: IncomingRequest
        let timers: Task<Void, Never>
        let isTest: Bool
    }

    @ObservationIgnored private let popups: PopupPresenter
    @ObservationIgnored private lazy var hotKey = HotKey { [weak self] in self?.toggleChooser() }
    /// macOS didn't accept the shortcut from the settings.
    private(set) var isShortcutRefused = false
    /// The request popup currently on screen.
    @ObservationIgnored private var incoming: Incoming?
    /// Requests from other buddies that arrived while a popup was already open.
    @ObservationIgnored private var queued: [IncomingRequest] = []
    /// All our recent requests (by id), so late replies still show.
    @ObservationIgnored private var ownRequests: [String: (buddyID: Buddy.ID, sentAt: Date)] = [:]
    @ObservationIgnored private var pendingTimeouts: [Buddy.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var meetupTimers: [Buddy.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var countdownTicker: Task<Void, Never>?
    @ObservationIgnored private var silenceTimer: Task<Void, Never>?
    /// How many "time for coffee" popups were shown (for the self-test).
    @ObservationIgnored private var meetupsShown = 0
    @ObservationIgnored private var nameChangeHello: Task<Void, Never>?

    func requestSettings() { settingsRequests += 1 }

    init(settings: AppSettings = AppSettings(), version: AppVersion? = AppVersion(Bundle.main.shortVersion)) {
        self.settings = settings
        popups = PopupPresenter(settings: settings)
        self.version = version
        updates = UpdateChecker(current: version)
        settingsTab = settings.isFirstLaunch ? .buddies : .general

        let notes = ReleaseNotes.bundled
        releaseNotes = notes.shown(for: version, limit: 3)
        if let version {
            // A fresh install has nothing to catch up on; an update from before What's New
            // has no version seen yet, so it gets the notes.
            if settings.isFirstLaunch { settings.lastSeenVersion = version }
            unseenReleaseNotes = !notes.unseen(since: settings.lastSeenVersion, upTo: version).isEmpty
        }
        client.onEvent = { [weak self] event, channel in self?.handle(event, on: channel) }
        settings.onChannelsChange = { [weak self] in
            // Its numbers and size no longer fit.
            self?.popups.closeChooser()
            self?.resubscribe()
        }
        settings.onAskShortcutChange = { [weak self] in self?.registerShortcut() }
        settings.onNameChange = { [weak self] in self?.scheduleNameChangeHello() }
        settings.onCheckForUpdatesChange = { [weak self] in
            guard let self else { return }
            updates.setEnabled(settings.checkForUpdates)
        }
        settings.onCountdownFormatChange = { [weak self] in self?.updateCountdown() }
        settings.onSnoozeChange = { [weak self] in self?.updateSilence() }
        updateSilence()

        // Network connections don't survive sleep; reconnect right away on wake.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.connect()
                self?.checkMeetups()
                self?.updateSilence()
                self?.updates.checkIfDue()
            }
        }
        // Quiet hours follow the clock on the wall.
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    // Foundation caches the time zone.
                    NSTimeZone.resetSystemTimeZone()
                    self?.updateSilence()
                }
            }
        }
    }

    func start() {
        connect()
        registerShortcut()
        updates.setEnabled(settings.checkForUpdates)
        // After upgrading from the single-channel version, introduce ourselves once so a
        // buddy on the new version learns our name (older versions ignore hellos).
        if let id = settings.migratedBuddyID, let buddy = settings.buddy(id) {
            sendHello(to: buddy)
        }
    }

    /// Catch up on what we missed while the app wasn't running (old requests are
    /// filtered out by age), or look back 10 minutes on a fresh install.
    private var since: String {
        settings.lastEventTime.map(String.init) ?? "10m"
    }

    /// Your home channel (for "add me" messages) plus every buddy's channel.
    private var channels: [Channel] {
        [settings.homeChannel] + settings.buddies.map(\.channel)
    }

    private func connect() {
        client.start(channels: channels, since: since)
    }

    private func resubscribe() {
        client.update(channels: channels, since: since)
    }

    var buddies: [Buddy] { settings.buddies }

    // MARK: - History

    /// The latest events, newest first, for the menu bar panel (as many as set in the settings).
    var recentActivity: [CoffeeEvent] { settings.history.recent(settings.recentCount) }

    /// Everything that happened with one buddy, newest first.
    func history(with buddyID: Buddy.ID) -> [CoffeeEvent] {
        settings.history.events(with: buddyID)
    }

    /// The buddy's current name, or the one they had if they're gone.
    func name(in event: CoffeeEvent) -> String {
        event.buddyID.flatMap(settings.buddy)?.displayName ?? event.buddyName
    }

    private func log(_ kind: CoffeeEvent.Kind, _ buddy: Buddy, date: Date = .now) {
        log(kind, buddyID: buddy.id, name: buddy.displayName, date: date)
    }

    private func log(_ kind: CoffeeEvent.Kind, buddyID: Buddy.ID?, name: String, date: Date = .now) {
        settings.record(CoffeeEvent(kind: kind, buddyID: buddyID, buddyName: name, date: date))
    }

    // MARK: - Buddies

    /// Adds the owner of a Kufi link: we both derive the same private channel from our
    /// keys, and an `add` message on their home channel makes their Kufi add us too.
    func addBuddy(link text: String) async throws {
        guard let link = BuddyLink(string: text) else {
            throw Channel(string: text) != nil ? AddError.oldLink : AddError.invalidLink
        }
        let identity = settings.identity
        guard link.publicKey != identity.publicKey else { throw AddError.ownLink }
        if let existing = settings.buddy(withKey: link.publicKey) {
            throw AddError.alreadyAdded(existing.displayName)
        }
        guard let channel = identity.pairChannel(with: link.publicKey, server: link.channel.server) else {
            throw AddError.invalidLink
        }
        if let existing = settings.buddy(on: channel) { throw AddError.alreadyAdded(existing.displayName) }

        let message = KufiMessage(kind: .add, requestID: UUID().uuidString, senderID: settings.clientID,
                                  senderName: settings.displayName, publicKey: Base64URL.encode(identity.publicKey))
        do {
            try await client.publish(message, to: link.channel)
        } catch {
            throw AddError.unreachable(error.localizedDescription)
        }
        // They may have added us in the meantime.
        guard settings.buddy(withKey: link.publicKey) == nil else { return }
        settings.addBuddy(Buddy(channel: channel, name: link.name ?? "", peerKey: link.publicKey, origin: .youAdded))
    }

    /// Someone pasted our link: add them right away and say hello on our new channel.
    private func handleAdd(_ message: KufiMessage, sentAt date: Date) {
        let identity = settings.identity
        guard let keyText = message.publicKey,
              let key = Base64URL.decode(keyText), key.count == 32,
              key != identity.publicKey
        else { return }
        if let existing = settings.buddy(withKey: key) {
            // We added each other at the same time; make sure they learn our name.
            if existing.peerID == nil { sendHello(to: existing) }
            return
        }
        guard let channel = identity.pairChannel(with: key, server: settings.server),
              settings.buddy(on: channel) == nil
        else { return }

        var buddy = Buddy(channel: channel, peerKey: key, origin: .theyAdded, addedAt: date)
        buddy.learn(from: message)
        replaceMigratedBuddy(sameAs: &buddy)
        settings.addBuddy(buddy)
        sendHello(to: buddy)

        log(.theyAdded, buddy)
        popups.showToast(badge: .sent, title: "\(buddy.displayName) added you",
                         subtitle: "You can now ask each other for coffee.", duration: 5)
    }

    /// The buddy from the old shared channel is the same person as a newly added one
    /// (same installation id): keep the new channel and drop the old one.
    private func replaceMigratedBuddy(sameAs buddy: inout Buddy) {
        guard let peerID = buddy.peerID,
              let old = settings.buddies.first(where: { $0.origin == .migrated && $0.peerID == peerID && $0.id != buddy.id })
        else { return }
        buddy.lastCoffeeAt = buddy.lastCoffeeAt ?? old.lastCoffeeAt
        settings.reassignHistory(from: old.id, to: buddy.id)
        forget(old)
        settings.removeBuddy(old.id)
    }

    /// Removes a buddy and tells their Kufi, so they disappear on both sides.
    func removeBuddy(_ id: Buddy.ID) {
        guard let buddy = settings.buddy(id) else { return }
        send(.bye, to: buddy.channel)
        forget(buddy)
        settings.removeBuddy(id)
    }

    /// Drops everything in flight with a buddy.
    private func forget(_ buddy: Buddy) {
        clearPending(buddy.id)
        clearMeetup(buddy.id)
        ownRequests = ownRequests.filter { $0.value.buddyID != buddy.id }
        queued.removeAll { $0.channel == buddy.channel }
        if let incoming, incoming.request.channel == buddy.channel {
            closeIncoming()
            showNextQueued()
        }
    }

    private func sendHello(to buddy: Buddy) {
        send(.hello, to: buddy.channel)
    }

    /// The name field updates on every keystroke; tell buddies once typing stopped.
    private func scheduleNameChangeHello() {
        nameChangeHello?.cancel()
        nameChangeHello = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            for buddy in settings.buddies {
                sendHello(to: buddy)
            }
        }
    }

    // MARK: - Asking

    /// - Parameter confirm: show a toast once sent (for the URL/hotkey trigger,
    ///   where the menu bar panel isn't open to show the waiting state).
    func askForCoffee(_ buddyID: Buddy.ID, confirm: Bool = false) {
        guard let buddy = settings.buddy(buddyID) else { return }
        if let meetup = meetups[buddyID] {
            if confirm {
                popups.showToast(badge: .waiting, title: "You're already having coffee with \(buddy.displayName)",
                                 subtitle: "At \(meetup.at.formatted(date: .omitted, time: .shortened))")
            }
            return
        }
        guard pending[buddyID] == nil else {
            if confirm {
                popups.showToast(badge: .waiting, title: "Already waiting for \(buddy.displayName)")
            }
            return
        }

        let request = PendingRequest(id: UUID().uuidString, buddyID: buddyID, sentAt: .now)
        pending[buddyID] = request
        ownRequests = ownRequests.filter { -$0.value.sentAt.timeIntervalSinceNow < Self.requestLifetime * 2 }
        ownRequests[request.id] = (buddyID, request.sentAt)
        pendingTimeouts[buddyID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.requestLifetime))
            guard !Task.isCancelled else { return }
            self?.pendingExpired(request)
        }

        let message = KufiMessage(kind: .request, requestID: request.id,
                                  senderID: settings.clientID, senderName: settings.displayName)
        Task {
            do {
                try await client.publish(message, to: buddy.channel)
                log(.youAsked, buddy, date: request.sentAt)
                if confirm {
                    popups.showToast(badge: .sent, title: "Coffee request sent to \(buddy.displayName)",
                                     subtitle: "Waiting for an answer…")
                }
            } catch {
                if pending[buddyID]?.id == request.id { clearPending(buddyID) }
                ownRequests.removeValue(forKey: request.id)
                popups.showToast(badge: .warning, title: "Couldn't send the request",
                                 subtitle: error.localizedDescription, duration: 6)
            }
        }
    }

    /// For `kufi://coffee?to=Name`. Without a name it asks your only buddy, or lets you choose.
    func askForCoffee(named name: String?) {
        let candidates = settings.buddies
        let match: Buddy? = if let name, !name.isEmpty {
            candidates.first { $0.displayName.localizedCaseInsensitiveCompare(name) == .orderedSame }
                ?? candidates.first { $0.displayName.localizedStandardContains(name) }
        } else if candidates.count == 1 {
            candidates.first
        } else {
            nil
        }

        if let match {
            askForCoffee(match.id, confirm: true)
        } else if let name, !name.isEmpty, !candidates.isEmpty {
            popups.showToast(badge: .warning, title: "No coffee buddy named “\(name)”")
        } else {
            showChooser()
        }
    }

    // MARK: - Chooser

    /// Who can be asked right now.
    var askChoices: AskChoices {
        AskChoices(buddies.map { .init(id: $0.id, isAvailable: pending[$0.id] == nil && meetups[$0.id] == nil) })
    }

    var lastAsked: Buddy.ID? { settings.history.lastAsked(among: buddies.map(\.id)) }

    /// What the global shortcut does.
    private func toggleChooser() {
        if popups.isChooserOpen {
            popups.closeChooser()
        } else {
            showChooser()
        }
    }

    private func showChooser() {
        if buddies.isEmpty {
            popups.showToast(badge: .warning, title: "No coffee buddies yet",
                             subtitle: "Add someone in Kufi's settings first.")
        } else if let incoming {
            // The chooser would cover the request.
            popups.nag()
            popups.showToast(badge: .coffee, title: "\(senderName(of: incoming.request)) is asking you",
                             subtitle: "Answer first, then ask someone else.")
        } else {
            popups.showChooser(for: self)
        }
    }

    private func registerShortcut() {
        isShortcutRefused = !hotKey.register(settings.askShortcut)
    }

    /// While recording a new shortcut, the current one must reach the settings.
    func pauseShortcut(_ isPaused: Bool) {
        if isPaused {
            hotKey.register(nil)
        } else {
            registerShortcut()
        }
    }

    func cancelRequest(_ buddyID: Buddy.ID) {
        guard let request = pending[buddyID] else { return }
        clearPending(buddyID)
        ownRequests.removeValue(forKey: request.id)
        guard let buddy = settings.buddy(buddyID) else { return }
        send(.cancel, requestID: request.id, to: buddy.channel)
        log(.youCancelled, buddy)
    }

    private func clearPending(_ buddyID: Buddy.ID) {
        pending[buddyID] = nil
        pendingTimeouts.removeValue(forKey: buddyID)?.cancel()
    }

    private func pendingExpired(_ request: PendingRequest) {
        guard pending[request.buddyID]?.id == request.id else { return }
        clearPending(request.buddyID)
        let name = settings.buddy(request.buddyID)?.displayName ?? Buddy.placeholderName
        log(.noAnswer, buddyID: request.buddyID, name: name)
        popups.showMessage(badge: .noAnswer, title: "No answer from \(name)",
                           subtitle: "Nobody reacted within 10 minutes. Maybe walk over?")
    }

    // MARK: - In 5 min

    private func startMeetup(for requestID: String, with buddyID: Buddy.ID, youAsked: Bool, answeredAt: Date) {
        let meetup = Meetup(requestID: requestID, buddyID: buddyID, youAsked: youAsked,
                            answeredAt: answeredAt, delay: meetupDelay)
        // A reply that arrives late (e.g. after being offline) has nothing left to count down.
        guard meetup.state(at: .now) == .upcoming else { return }
        clearMeetup(buddyID)
        meetups[buddyID] = meetup
        meetupTimers[buddyID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(meetup.at.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            self?.meetupDue(meetup)
        }
        updateCountdown()
    }

    private func clearMeetup(_ buddyID: Buddy.ID) {
        guard meetups.removeValue(forKey: buddyID) != nil else { return }
        meetupTimers.removeValue(forKey: buddyID)?.cancel()
        updateCountdown()
    }

    /// Follows the next coffee, changing `countdownSeconds` once a minute or second.
    private func updateCountdown() {
        countdownTicker?.cancel()
        let next = meetups.values.min { $0.at < $1.at }
        countdownSeconds = next?.secondsLeft(at: .now)
        guard let next else { return }
        let format = settings.countdownFormat
        countdownTicker = Task { [weak self] in
            while let seconds = next.secondsLeft(at: .now) {
                self?.countdownSeconds = seconds
                let nextChange = next.at.addingTimeInterval(-Double(format.nextChange(after: seconds)))
                try? await Task.sleep(for: .seconds(nextChange.timeIntervalSinceNow))
                guard !Task.isCancelled else { return }
            }
        }
    }

    /// After waking from sleep: timers may have been due meanwhile.
    private func checkMeetups() {
        for meetup in meetups.values where meetup.state(at: .now) != .upcoming {
            meetupDue(meetup)
        }
        updateCountdown()
    }

    private func meetupDue(_ meetup: Meetup) {
        guard meetups[meetup.buddyID] == meetup else { return }
        clearMeetup(meetup.buddyID)
        // Hours later (the Mac was asleep), the popup would only be confusing.
        guard meetup.state(at: .now) != .stale else { return }
        meetupsShown += 1
        let name = settings.buddy(meetup.buddyID)?.displayName ?? Buddy.placeholderName
        popups.showMessage(badge: .coffee, title: "Time for coffee with \(name)",
                           subtitle: meetup.youAsked ? "\(name) should be on the way." : "\(name) is expecting you.",
                           sound: .hero, duration: 30)
    }

    /// Calls off a coffee agreed on with "In 5 min", on both Macs.
    func callOffMeetup(_ buddyID: Buddy.ID) {
        guard let meetup = meetups[buddyID] else { return }
        clearMeetup(buddyID)
        guard let buddy = settings.buddy(buddyID) else { return }
        // Older Kufis ignore a cancel for a request that's no longer open.
        send(.cancel, requestID: meetup.requestID, to: buddy.channel)
        log(.youCalledOff, buddy)
    }

    private func send(_ kind: KufiMessage.Kind, requestID: String = UUID().uuidString,
                      answer: CoffeeAnswer? = nil, to channel: Channel) {
        let message = KufiMessage(kind: kind, requestID: requestID, senderID: settings.clientID,
                                  senderName: settings.displayName, answer: answer)
        Task {
            do {
                try await client.publish(message, to: channel)
            } catch {
                // Hellos and byes are best effort; only answers are worth a notice.
                guard kind == .reply || kind == .cancel else { return }
                popups.showToast(badge: .warning, title: "Couldn't send your answer",
                                 subtitle: error.localizedDescription, duration: 6)
            }
        }
    }

    // MARK: - Receiving

    private func handle(_ event: NtfyEvent, on channel: Channel) {
        settings.lastEventTime = max(event.time, settings.lastEventTime ?? 0)
        guard let text = event.message,
              let message = KufiMessage.decode(text),
              message.senderID != settings.clientID
        else { return }

        // Adds and byes change who your buddies are; a replay must never undo later changes.
        if message.kind == .add || message.kind == .bye,
           !settings.markHandled(message.requestID) {
            return
        }

        if channel == settings.homeChannel {
            if message.kind == .add { handleAdd(message, sentAt: event.date) }
            return
        }

        guard let before = settings.buddy(on: channel) else { return }

        var learned = before
        let isNewPeer = learned.learn(from: message)
        if isNewPeer { replaceMigratedBuddy(sameAs: &learned) }
        settings.updateBuddy(before.id) { $0 = learned }
        guard let buddy = settings.buddy(before.id) else { return }

        switch message.kind {
        case .add:
            return

        case .hello:
            // Answer the first hello from someone new, so they learn our name too.
            // Their Kufi already knows us by then, so it won't answer back again.
            if isNewPeer { sendHello(to: buddy) }

        case .bye:
            forget(buddy)
            settings.removeBuddy(buddy.id)
            log(.theyRemoved, buddy)
            popups.showToast(badge: .cancelled, title: "\(buddy.displayName) removed you as a coffee buddy")

        case .request:
            let age = Date.now.timeIntervalSince(event.date)
            guard age < Self.requestLifetime,
                  settings.markHandled(message.requestID)
            else { return }

            let request = IncomingRequest(message: message, channel: channel, sentAt: event.date)
            // The timer may be a moment late.
            updateSilence()
            if silence != nil {
                reply(to: request, with: .snoozed)
                log(.youAnswered(.snoozed), buddy)
            } else if incoming == nil {
                showIncoming(request, isTest: false)
            } else {
                queued.append(request)
            }

        case .reply:
            guard let own = ownRequests[message.requestID],
                  own.buddyID == buddy.id,
                  -own.sentAt.timeIntervalSinceNow < Self.requestLifetime * 2,
                  let answer = message.answer
            else { return }
            if pending[buddy.id]?.id == message.requestID { clearPending(buddy.id) }
            if answer.isPositive {
                settings.updateBuddy(buddy.id) { $0.lastCoffeeAt = .now }
            }
            // The latest answer wins: "In 5 min" (re)starts the countdown, "Let's go" ends it.
            if answer == .fiveMinutes {
                startMeetup(for: message.requestID, with: buddy.id, youAsked: true, answeredAt: event.date)
            } else if answer == .onMyWay {
                clearMeetup(buddy.id)
            }
            let title = answer.title(name: buddy.displayName)
            log(.theyAnswered(answer), buddy)
            popups.showMessage(badge: answer.badge, title: title, subtitle: answer.subtitle,
                               sound: answer.isPositive ? .hero : .pop)

        case .cancel:
            if meetups[buddy.id]?.requestID == message.requestID {
                clearMeetup(buddy.id)
                log(.theyCalledOff, buddy)
                popups.showToast(badge: .cancelled, title: "\(buddy.displayName) called off the coffee")
                return
            }
            if incoming?.request.message.requestID == message.requestID {
                closeIncoming()
                showNextQueued()
            } else if queued.contains(where: { $0.message.requestID == message.requestID }) {
                queued.removeAll { $0.message.requestID == message.requestID }
            } else {
                return
            }
            log(.theyCancelled, buddy)
            popups.showToast(badge: .cancelled, title: "\(buddy.displayName) cancelled the coffee")
        }
    }

    /// The name to show for a request: what we know about the buddy, else what they sent.
    private func senderName(of request: IncomingRequest) -> String {
        settings.buddy(on: request.channel)?.displayName ?? request.message.senderName
    }

    private func showIncoming(_ request: IncomingRequest, isTest: Bool) {
        closeIncoming()

        let requestID = request.message.requestID
        let expiresAt = request.expiresAt
        popups.showRequest(senderName: senderName(of: request), sentAt: request.sentAt,
                           expiresAt: expiresAt) { [weak self] answer in
            self?.answerIncoming(requestID, with: answer)
        }

        let timers = Task { [weak self] in
            while !Task.isCancelled {
                let remaining = expiresAt.timeIntervalSinceNow
                if remaining <= 0 {
                    self?.answerIncoming(requestID, with: .missed)
                    return
                }
                try? await Task.sleep(for: .seconds(min(Self.nagInterval, remaining)))
                guard !Task.isCancelled else { return }
                if expiresAt.timeIntervalSinceNow > 0 { self?.popups.nag() }
            }
        }
        incoming = Incoming(request: request, timers: timers, isTest: isTest)
    }

    /// Shows the next waiting request; ones that expired meanwhile count as missed.
    private func showNextQueued() {
        while incoming == nil, !queued.isEmpty {
            let next = queued.removeFirst()
            if next.expiresAt > .now {
                showIncoming(next, isTest: false)
            } else {
                recordAnswer(.missed, to: next)
            }
        }
    }

    private func answerIncoming(_ requestID: String, with answer: CoffeeAnswer) {
        guard let current = incoming, current.request.message.requestID == requestID else { return }
        closeIncoming()
        if !current.isTest {
            recordAnswer(answer, to: current.request)
        }
        showNextQueued()
    }

    private func recordAnswer(_ answer: CoffeeAnswer, to request: IncomingRequest) {
        if answer == .missed { unseenMissed += 1 }
        log(.youAnswered(answer), buddyID: settings.buddy(on: request.channel)?.id, name: senderName(of: request))
        if answer.isPositive, let buddy = settings.buddy(on: request.channel) {
            settings.updateBuddy(buddy.id) { $0.lastCoffeeAt = .now }
            if answer == .fiveMinutes {
                startMeetup(for: request.message.requestID, with: buddy.id, youAsked: false, answeredAt: .now)
            } else {
                clearMeetup(buddy.id)
            }
        }
        reply(to: request, with: answer)
    }

    private func reply(to request: IncomingRequest, with answer: CoffeeAnswer) {
        send(.reply, requestID: request.message.requestID, answer: answer, to: request.channel)
    }

    private func closeIncoming() {
        guard let current = incoming else { return }
        incoming = nil
        current.timers.cancel()
        popups.closeRequest()
    }

    // MARK: - UI actions

    func showTestPopup() {
        let message = KufiMessage(kind: .request, requestID: "test-\(UUID().uuidString)",
                                  senderID: "test", senderName: "Your coffee buddy")
        // The test popup never replies, so the channel is never used.
        let request = IncomingRequest(message: message, channel: .generate(), sentAt: .now)
        showIncoming(request, isTest: true)
    }

    func snooze(for duration: TimeInterval) {
        settings.snoozedUntil = now().addingTimeInterval(duration)
    }

    func snoozeForRestOfDay() {
        let calendar = Calendar.current
        settings.snoozedUntil = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now()))
    }

    /// Ends the snooze. During quiet hours, requests come through until the next quiet
    /// period starts.
    func resume() {
        var schedule = settings.snoozeSchedule
        schedule.resume(at: now(), calendar: .current)
        settings.snoozedUntil = schedule.snoozedUntil
        settings.resumedUntil = schedule.resumedUntil
    }

    /// Takes back "Resume" during quiet hours.
    func returnToQuietHours() {
        settings.resumedUntil = nil
    }

    /// Finds out whether it's quiet, now and again whenever that may change.
    private func updateSilence() {
        silenceTimer?.cancel()
        silenceTimer = nil
        let schedule = settings.snoozeSchedule
        let calendar = Calendar.current
        let now = now()
        silence = schedule.silence(at: now, calendar: calendar)
        isQuietPeriodSkipped = schedule.isQuietPeriodSkipped(at: now, calendar: calendar)
        guard let next = schedule.nextChange(after: now, calendar: calendar) else { return }
        silenceTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(next.timeIntervalSince(now)))
            guard !Task.isCancelled else { return }
            self?.updateSilence()
        }
    }

    func markMissedSeen() {
        unseenMissed = 0
    }

    // MARK: - What's new

    func markReleaseNotesSeen() {
        unseenReleaseNotes = false
        guard let version else { return }
        if settings.lastSeenVersion.map({ $0 < version }) ?? true {
            settings.lastSeenVersion = version
        }
    }

    // MARK: - Updates

    /// A newer version than this one, if an automatic or manual check found one.
    var availableUpdate: LatestRelease? {
        guard let latest = updates.latest, UpdateCheck.isNewer(latest, than: version) else { return nil }
        return latest
    }

    /// The update the menu bar panel points to, until it's dismissed.
    var updateHint: LatestRelease? {
        guard let latest = updates.latest,
              UpdateCheck.showsHint(for: latest, current: version, dismissed: settings.dismissedUpdate)
        else { return nil }
        return latest
    }

    func dismissUpdateHint() {
        guard let latest = updates.latest else { return }
        settings.dismissedUpdate = latest.version
    }

    #if DEBUG
    func debugMutePopups() {
        popups.isMuted = true
    }

    var debugHasIncomingRequest: Bool { incoming != nil }

    var debugMeetupsShown: Int { meetupsShown }

    /// Answers the request popup that's currently open, as if the button was clicked.
    func debugAnswerIncoming(with answer: CoffeeAnswer) {
        guard let id = incoming?.request.message.requestID else { return }
        answerIncoming(id, with: answer)
    }

    func debugSetState(pending: [PendingRequest], meetups: [Meetup] = [], history: [CoffeeEvent]) {
        self.pending = Dictionary(uniqueKeysWithValues: pending.map { ($0.buddyID, $0) })
        self.meetups = Dictionary(uniqueKeysWithValues: meetups.map { ($0.buddyID, $0) })
        updateCountdown()
        settings.debugSetHistory(history)
    }
    #endif
}
