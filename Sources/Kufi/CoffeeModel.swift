import AppKit
import KufiCore
import Observation

/// The heart of Kufi: manages contacts, sends and receives coffee requests and drives
/// the UI state.
@MainActor
@Observable
final class CoffeeModel {
    /// How long a coffee request stays open before it counts as missed.
    nonisolated static let requestLifetime: TimeInterval = 10 * 60
    /// While a request popup is open, re-play the sound and shake it this often.
    static let nagInterval: TimeInterval = 60
    static let maxActivity = 5

    struct PendingRequest: Equatable {
        let id: String
        let contactID: Contact.ID
        let sentAt: Date
        var expiresAt: Date { sentAt.addingTimeInterval(CoffeeModel.requestLifetime) }
    }

    struct Activity: Identifiable {
        let id = UUID()
        let badge: Badge
        let text: String
        let date: Date
    }

    enum JoinError: LocalizedError {
        case alreadyAdded(String)

        var errorDescription: String? {
            switch self {
            case .alreadyAdded(let name): "You're already connected with \(name) on this link."
            }
        }
    }

    let settings: AppSettings
    let client = NtfyClient()

    /// Our own requests that haven't been answered yet, one per contact.
    private(set) var pending: [Contact.ID: PendingRequest] = [:]
    /// Most recent first.
    private(set) var activity: [Activity] = []
    /// Requests that expired on this Mac without an answer; shown as a badge in the menu bar.
    private(set) var unseenMissed = 0
    /// The selected settings tab, so other places can open the settings on a specific tab.
    var settingsTab: SettingsTab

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

    @ObservationIgnored private let popups = PopupPresenter()
    /// The request popup currently on screen.
    @ObservationIgnored private var incoming: Incoming?
    /// Requests from other contacts that arrived while a popup was already open.
    @ObservationIgnored private var queued: [IncomingRequest] = []
    /// All our recent requests (by id), so late replies still show.
    @ObservationIgnored private var ownRequests: [String: (contactID: Contact.ID, sentAt: Date)] = [:]
    @ObservationIgnored private var pendingTimeouts: [Contact.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var nameChangeHello: Task<Void, Never>?

    init(settings: AppSettings = AppSettings()) {
        self.settings = settings
        settingsTab = settings.isFirstLaunch ? .contacts : .general
        client.onEvent = { [weak self] event, channel in self?.handle(event, on: channel) }
        settings.onChannelsChange = { [weak self] in self?.resubscribe() }
        settings.onNameChange = { [weak self] in self?.scheduleNameChangeHello() }

        // Network connections don't survive sleep; reconnect right away on wake.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.connect() }
        }
    }

    func start() {
        connect()
        // After upgrading from the single-channel version, introduce ourselves once so a
        // buddy on the new version learns our name (older versions ignore hellos).
        if let id = settings.migratedContactID, let contact = settings.contact(id) {
            sendHello(to: contact)
        }
    }

    /// Catch up on what we missed while the app wasn't running (old requests are
    /// filtered out by age), or look back 10 minutes on a fresh install.
    private var since: String {
        settings.lastEventTime.map(String.init) ?? "10m"
    }

    private func connect() {
        client.start(channels: settings.contacts.map(\.channel), since: since)
    }

    private func resubscribe() {
        client.update(channels: settings.contacts.map(\.channel), since: since)
    }

    var contacts: [Contact] { settings.contacts }

    // MARK: - Contacts

    /// Creates a new private channel for someone to join. They show up as
    /// "invited" until their Kufi says hello.
    @discardableResult
    func createInvite() -> Contact {
        let contact = Contact(channel: .generate())
        settings.addContact(contact)
        return contact
    }

    /// Joins a link someone sent us and says hello so they learn who we are.
    func join(_ channel: Channel) throws {
        if let existing = settings.contact(on: channel) {
            throw JoinError.alreadyAdded(existing.displayName)
        }
        let contact = Contact(channel: channel)
        settings.addContact(contact)
        sendHello(to: contact)
    }

    /// Removes a contact and tells their Kufi, so it doesn't keep showing us as connected.
    func removeContact(_ id: Contact.ID) {
        guard let contact = settings.contact(id) else { return }
        if contact.status != .removedByPeer {
            send(.bye, to: contact.channel)
        }
        forget(contact)
        settings.removeContact(id)
    }

    /// Drops everything in flight with a contact.
    private func forget(_ contact: Contact) {
        clearPending(contact.id)
        ownRequests = ownRequests.filter { $0.value.contactID != contact.id }
        queued.removeAll { $0.channel == contact.channel }
        if let incoming, incoming.request.channel == contact.channel {
            closeIncoming()
            showNextQueued()
        }
    }

    private func sendHello(to contact: Contact) {
        send(.hello, to: contact.channel)
    }

    /// The name field updates on every keystroke; tell contacts once typing stopped.
    private func scheduleNameChangeHello() {
        nameChangeHello?.cancel()
        nameChangeHello = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            for contact in settings.contacts where contact.status != .removedByPeer {
                sendHello(to: contact)
            }
        }
    }

    // MARK: - Asking

    /// The contacts you can ask right now.
    var askableContacts: [Contact] { settings.contacts.filter(\.canAsk) }

    /// - Parameter confirm: show a toast once sent (for the URL/hotkey trigger,
    ///   where the menu bar panel isn't open to show the waiting state).
    func askForCoffee(_ contactID: Contact.ID, confirm: Bool = false) {
        guard let contact = settings.contact(contactID), contact.canAsk else { return }
        guard pending[contactID] == nil else {
            if confirm {
                popups.showToast(badge: .waiting, title: "Already waiting for \(contact.displayName)")
            }
            return
        }

        let request = PendingRequest(id: UUID().uuidString, contactID: contactID, sentAt: .now)
        pending[contactID] = request
        ownRequests = ownRequests.filter { -$0.value.sentAt.timeIntervalSinceNow < Self.requestLifetime * 2 }
        ownRequests[request.id] = (contactID, request.sentAt)
        pendingTimeouts[contactID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.requestLifetime))
            guard !Task.isCancelled else { return }
            self?.pendingExpired(request)
        }

        let message = KufiMessage(kind: .request, requestID: request.id,
                                  senderID: settings.clientID, senderName: settings.displayName)
        Task {
            do {
                try await client.publish(message, to: contact.channel)
                if confirm {
                    popups.showToast(badge: .sent, title: "Coffee request sent to \(contact.displayName)",
                                     subtitle: "Waiting for an answer…")
                }
            } catch {
                if pending[contactID]?.id == request.id { clearPending(contactID) }
                ownRequests.removeValue(forKey: request.id)
                popups.showToast(badge: .warning, title: "Couldn't send the request",
                                 subtitle: error.localizedDescription, duration: 6)
            }
        }
    }

    /// For `kufi://coffee?to=Name`. Without a name it asks your only contact.
    func askForCoffee(named name: String?) {
        let candidates = askableContacts
        let match: Contact? = if let name, !name.isEmpty {
            candidates.first { $0.displayName.localizedCaseInsensitiveCompare(name) == .orderedSame }
                ?? candidates.first { $0.displayName.localizedStandardContains(name) }
        } else if candidates.count == 1 {
            candidates.first
        } else {
            nil
        }

        if let match {
            askForCoffee(match.id, confirm: true)
        } else if candidates.isEmpty {
            popups.showToast(badge: .warning, title: "No contacts yet",
                             subtitle: "Add someone in Kufi's settings first.")
        } else if let name, !name.isEmpty {
            popups.showToast(badge: .warning, title: "No contact named “\(name)”")
        } else {
            popups.showToast(badge: .warning, title: "Who do you want to ask?",
                             subtitle: "Use kufi://coffee?to=Name with several contacts.", duration: 6)
        }
    }

    func cancelRequest(_ contactID: Contact.ID) {
        guard let request = pending[contactID] else { return }
        clearPending(contactID)
        ownRequests.removeValue(forKey: request.id)
        guard let contact = settings.contact(contactID) else { return }
        send(.cancel, requestID: request.id, to: contact.channel)
    }

    private func clearPending(_ contactID: Contact.ID) {
        pending[contactID] = nil
        pendingTimeouts.removeValue(forKey: contactID)?.cancel()
    }

    private func pendingExpired(_ request: PendingRequest) {
        guard pending[request.contactID]?.id == request.id else { return }
        clearPending(request.contactID)
        let name = settings.contact(request.contactID)?.displayName ?? Contact.placeholderName
        log(.noAnswer, "\(name) didn't answer")
        popups.showMessage(badge: .noAnswer, title: "No answer from \(name)",
                           subtitle: "Nobody reacted within 10 minutes. Maybe walk over?")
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
              message.senderID != settings.clientID,
              let before = settings.contact(on: channel)
        else { return }

        var isNewPeer = false
        settings.updateContact(before.id) { isNewPeer = $0.learn(from: message) }
        guard let contact = settings.contact(before.id) else { return }

        if before.status == .invited && contact.status == .connected {
            popups.showToast(badge: .sent, title: "Connected with \(contact.displayName)",
                             subtitle: "You can now ask them for coffee.", duration: 5)
            log(.sent, "Connected with \(contact.displayName)")
        }

        switch message.kind {
        case .hello:
            // Answer the first hello from someone new, so they learn our name too.
            // Their Kufi already knows us by then, so it won't answer back again.
            if isNewPeer { sendHello(to: contact) }

        case .bye:
            forget(contact)
            log(.cancelled, "\(contact.displayName) removed you as a contact")
            popups.showToast(badge: .cancelled, title: "\(contact.displayName) removed you as a contact")

        case .request:
            let age = Date.now.timeIntervalSince(event.date)
            guard age < Self.requestLifetime,
                  settings.markRequestHandled(message.requestID)
            else { return }

            let request = IncomingRequest(message: message, channel: channel, sentAt: event.date)
            if settings.isSnoozed {
                reply(to: request, with: .snoozed)
                log(.snoozed, "\(contact.displayName) asked while you were snoozed")
            } else if incoming == nil {
                showIncoming(request, isTest: false)
            } else {
                queued.append(request)
            }

        case .reply:
            guard let own = ownRequests[message.requestID],
                  own.contactID == contact.id,
                  -own.sentAt.timeIntervalSinceNow < Self.requestLifetime * 2,
                  let answer = message.answer
            else { return }
            if pending[contact.id]?.id == message.requestID { clearPending(contact.id) }
            if answer.isPositive {
                settings.updateContact(contact.id) { $0.lastCoffeeAt = .now }
            }
            let title = answer.title(name: contact.displayName)
            log(answer.badge, title)
            popups.showMessage(badge: answer.badge, title: title, subtitle: answer.subtitle,
                               sound: answer.isPositive ? "Hero" : "Pop")

        case .cancel:
            if incoming?.request.message.requestID == message.requestID {
                closeIncoming()
                showNextQueued()
            } else if queued.contains(where: { $0.message.requestID == message.requestID }) {
                queued.removeAll { $0.message.requestID == message.requestID }
            } else {
                return
            }
            log(.cancelled, "\(contact.displayName) cancelled the coffee")
            popups.showToast(badge: .cancelled, title: "\(contact.displayName) cancelled the coffee")
        }
    }

    /// The name to show for a request: what we know about the contact, else what they sent.
    private func senderName(of request: IncomingRequest) -> String {
        settings.contact(on: request.channel)?.displayName ?? request.message.senderName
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
        let name = senderName(of: request)
        if answer == .missed {
            unseenMissed += 1
            log(.missed, "You missed a coffee from \(name)")
        } else {
            log(answer.badge, "You told \(name): \(answer.shortLabel)")
        }
        if answer.isPositive, let contact = settings.contact(on: request.channel) {
            settings.updateContact(contact.id) { $0.lastCoffeeAt = .now }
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
        settings.snoozedUntil = Date.now.addingTimeInterval(duration)
    }

    func snoozeForRestOfDay() {
        let calendar = Calendar.current
        settings.snoozedUntil = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now))
    }

    func resume() {
        settings.snoozedUntil = nil
    }

    func markMissedSeen() {
        unseenMissed = 0
    }

    #if DEBUG
    func debugSetState(pending: [PendingRequest], activity: [Activity]) {
        self.pending = Dictionary(uniqueKeysWithValues: pending.map { ($0.contactID, $0) })
        self.activity = activity
    }
    #endif

    private func log(_ badge: Badge, _ text: String) {
        activity.insert(Activity(badge: badge, text: text, date: .now), at: 0)
        if activity.count > Self.maxActivity {
            activity.removeLast(activity.count - Self.maxActivity)
        }
    }
}
