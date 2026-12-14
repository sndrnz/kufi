import AppKit
import KufiCore
import Observation

/// Persistent settings, stored in UserDefaults.
@MainActor
@Observable
final class AppSettings {
    private enum Key {
        static let name = "name"
        static let channel = "channel"
        static let clientID = "clientID"
        static let lastEventID = "lastEventID"
        static let snoozedUntil = "snoozedUntil"
        static let handledRequests = "handledRequests"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var name: String {
        didSet { defaults.set(name, forKey: Key.name) }
    }

    private(set) var channel: Channel?

    var snoozedUntil: Date? {
        didSet { defaults.set(snoozedUntil, forKey: Key.snoozedUntil) }
    }

    /// Random id per installation, so we can ignore our own messages on the topic.
    @ObservationIgnored let clientID: String

    /// True when Kufi created a fresh channel on this launch (first run).
    @ObservationIgnored private(set) var createdChannelOnLaunch = false

    /// Called after the channel changed, so the client can reconnect.
    @ObservationIgnored var onChannelChange: (() -> Void)?

    /// The last ntfy message id we processed; used to catch up after a restart.
    var lastEventID: String? {
        get { defaults.string(forKey: Key.lastEventID) }
        set { defaults.set(newValue, forKey: Key.lastEventID) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let id = defaults.string(forKey: Key.clientID) {
            clientID = id
        } else {
            clientID = UUID().uuidString
            defaults.set(clientID, forKey: Key.clientID)
        }

        name = defaults.string(forKey: Key.name)
            ?? NSFullUserName().split(separator: " ").first.map(String.init)
            ?? ""
        snoozedUntil = defaults.object(forKey: Key.snoozedUntil) as? Date

        if let stored = defaults.string(forKey: Key.channel), let channel = Channel(string: stored) {
            self.channel = channel
        } else {
            let channel = Channel.generate()
            self.channel = channel
            defaults.set(channel.inviteLink, forKey: Key.channel)
            createdChannelOnLaunch = true
        }
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Your coffee buddy" : trimmed
    }

    var isSnoozed: Bool {
        guard let snoozedUntil else { return false }
        return snoozedUntil > .now
    }

    func setChannel(_ newChannel: Channel) {
        guard newChannel != channel else { return }
        channel = newChannel
        defaults.set(newChannel.inviteLink, forKey: Key.channel)
        lastEventID = nil
        onChannelChange?()
    }

    /// Remembers a request id so it's never shown twice, even across restarts
    /// (ntfy may replay messages from the same second when catching up).
    /// Returns `false` if the request was already handled.
    func markRequestHandled(_ requestID: String) -> Bool {
        var handled = defaults.dictionary(forKey: Key.handledRequests) as? [String: Double] ?? [:]
        let now = Date.now.timeIntervalSince1970
        handled = handled.filter { now - $0.value < 24 * 3600 }
        guard handled[requestID] == nil else { return false }
        handled[requestID] = now
        defaults.set(handled, forKey: Key.handledRequests)
        return true
    }
}
