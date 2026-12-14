import AppKit
import KufiCore
import Observation

/// The heart of Kufi: sends and receives coffee requests and drives the UI state.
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
        let sentAt: Date
        var expiresAt: Date { sentAt.addingTimeInterval(CoffeeModel.requestLifetime) }
    }

    struct Activity: Identifiable {
        let id = UUID()
        let badge: Badge
        let text: String
        let date: Date
    }

    let settings: AppSettings
    let client = NtfyClient()

    /// Our own request that hasn't been answered yet.
    private(set) var pending: PendingRequest?
    /// Most recent first.
    private(set) var activity: [Activity] = []
    /// Requests that expired on this Mac without an answer; shown as a badge in the menu bar.
    private(set) var unseenMissed = 0

    private struct Incoming {
        let message: KufiMessage
        let sentAt: Date
        let timers: Task<Void, Never>
        let isTest: Bool
    }

    @ObservationIgnored private let popups = PopupPresenter()
    @ObservationIgnored private var incoming: Incoming?
    /// All our recent requests (by id → sent date), so late replies from several people still show.
    @ObservationIgnored private var ownRequests: [String: Date] = [:]
    @ObservationIgnored private var pendingTimeout: Task<Void, Never>?

    init(settings: AppSettings = AppSettings()) {
        self.settings = settings
        client.onEvent = { [weak self] event in self?.handle(event) }
        settings.onChannelChange = { [weak self] in self?.connect() }

        // Network connections don't survive sleep; reconnect right away on wake.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.connect() }
        }
    }

    func start() {
        connect()
    }

    private func connect() {
        guard let channel = settings.channel else {
            client.stop()
            return
        }
        // Catch up on what we missed while the app wasn't running (old requests are
        // filtered out by age), or look back 10 minutes on a fresh channel.
        client.start(channel: channel, since: settings.lastEventID ?? "10m")
    }

    // MARK: - Asking

    /// - Parameter confirm: show a toast once sent (for the URL/hotkey trigger,
    ///   where the menu bar panel isn't open to show the waiting state).
    func askForCoffee(confirm: Bool = false) {
        guard let channel = settings.channel else { return }
        guard pending == nil else {
            if confirm {
                popups.showToast(badge: .waiting, title: "Already waiting for an answer")
            }
            return
        }

        let request = PendingRequest(id: UUID().uuidString, sentAt: .now)
        pending = request
        ownRequests = ownRequests.filter { -$0.value.timeIntervalSinceNow < Self.requestLifetime * 2 }
        ownRequests[request.id] = request.sentAt
        pendingTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.requestLifetime))
            guard !Task.isCancelled else { return }
            self?.pendingExpired(request.id)
        }

        let message = KufiMessage(kind: .request, requestID: request.id,
                                  senderID: settings.clientID, senderName: settings.displayName)
        Task {
            do {
                try await client.publish(message, to: channel)
                if confirm {
                    popups.showToast(badge: .sent, title: "Coffee request sent", subtitle: "Waiting for an answer…")
                }
            } catch {
                if pending?.id == request.id { clearPending() }
                ownRequests.removeValue(forKey: request.id)
                popups.showToast(badge: .warning, title: "Couldn't send the request",
                                 subtitle: error.localizedDescription, duration: 6)
            }
        }
    }

    func cancelRequest() {
        guard let request = pending else { return }
        clearPending()
        ownRequests.removeValue(forKey: request.id)
        send(KufiMessage(kind: .cancel, requestID: request.id,
                         senderID: settings.clientID, senderName: settings.displayName))
    }

    private func clearPending() {
        pending = nil
        pendingTimeout?.cancel()
        pendingTimeout = nil
    }

    private func pendingExpired(_ requestID: String) {
        guard pending?.id == requestID else { return }
        clearPending()
        log(.noAnswer, "Nobody answered your coffee request")
        popups.showMessage(badge: .noAnswer, title: "No answer",
                           subtitle: "Nobody reacted within 10 minutes. Maybe walk over?")
    }

    private func send(_ message: KufiMessage) {
        guard let channel = settings.channel else { return }
        Task {
            do {
                try await client.publish(message, to: channel)
            } catch {
                popups.showToast(badge: .warning, title: "Couldn't send your answer",
                                 subtitle: error.localizedDescription, duration: 6)
            }
        }
    }

    // MARK: - Receiving

    private func handle(_ event: NtfyEvent) {
        settings.lastEventID = event.id
        guard let text = event.message,
              let message = KufiMessage.decode(text),
              message.senderID != settings.clientID
        else { return }

        switch message.kind {
        case .request:
            let age = Date.now.timeIntervalSince(event.date)
            guard age < Self.requestLifetime,
                  settings.markRequestHandled(message.requestID)
            else { return }

            if settings.isSnoozed {
                reply(to: message, with: .snoozed)
                log(.snoozed, "\(message.senderName) asked while you were snoozed")
            } else {
                showIncoming(message, sentAt: event.date, isTest: false)
            }

        case .reply:
            guard let sentAt = ownRequests[message.requestID],
                  -sentAt.timeIntervalSinceNow < Self.requestLifetime * 2,
                  let answer = message.answer
            else { return }
            if pending?.id == message.requestID { clearPending() }
            let title = answer.title(name: message.senderName)
            log(answer.badge, title)
            popups.showMessage(badge: answer.badge, title: title, subtitle: answer.subtitle,
                               sound: answer.isPositive ? "Hero" : "Pop")

        case .cancel:
            guard incoming?.message.requestID == message.requestID else { return }
            closeIncoming()
            log(.cancelled, "\(message.senderName) cancelled the coffee")
            popups.showToast(badge: .cancelled, title: "\(message.senderName) cancelled the coffee")
        }
    }

    private func showIncoming(_ message: KufiMessage, sentAt: Date, isTest: Bool) {
        closeIncoming()

        let requestID = message.requestID
        let expiresAt = sentAt.addingTimeInterval(Self.requestLifetime)
        popups.showRequest(senderName: message.senderName, sentAt: sentAt, expiresAt: expiresAt) { [weak self] answer in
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
        incoming = Incoming(message: message, sentAt: sentAt, timers: timers, isTest: isTest)
    }

    private func answerIncoming(_ requestID: String, with answer: CoffeeAnswer) {
        guard let current = incoming, current.message.requestID == requestID else { return }
        closeIncoming()
        guard !current.isTest else { return }

        let name = current.message.senderName
        if answer == .missed {
            unseenMissed += 1
            log(.missed, "You missed a coffee from \(name)")
        } else {
            log(answer.badge, "You told \(name): \(answer.shortLabel)")
        }
        reply(to: current.message, with: answer)
    }

    private func reply(to request: KufiMessage, with answer: CoffeeAnswer) {
        send(KufiMessage(kind: .reply, requestID: request.requestID,
                         senderID: settings.clientID, senderName: settings.displayName, answer: answer))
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
        showIncoming(message, sentAt: .now, isTest: true)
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
    func debugSetState(pending: PendingRequest?, activity: [Activity]) {
        self.pending = pending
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
