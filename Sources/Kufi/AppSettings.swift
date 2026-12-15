import AppKit
import KufiCore
import Observation

/// Persistent settings, stored in UserDefaults.
@MainActor
@Observable
final class AppSettings {
    private enum Key {
        static let name = "name"
        static let contacts = "contacts"
        /// The single shared channel from before contacts; migrated on first launch.
        static let legacyChannel = "channel"
        static let clientID = "clientID"
        static let lastEventTime = "lastEventTime"
        static let snoozedUntil = "snoozedUntil"
        static let handledRequests = "handledRequests"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var name: String {
        didSet {
            defaults.set(name, forKey: Key.name)
            onNameChange?()
        }
    }

    private(set) var contacts: [Contact] {
        didSet {
            defaults.set(Contact.encodeList(contacts), forKey: Key.contacts)
            if contacts.map(\.channel) != oldValue.map(\.channel) { onChannelsChange?() }
        }
    }

    var snoozedUntil: Date? {
        didSet { defaults.set(snoozedUntil, forKey: Key.snoozedUntil) }
    }

    /// Random id per installation, so we can ignore our own messages on the topic.
    @ObservationIgnored let clientID: String

    /// True on the very first launch, so the settings open on the Contacts tab.
    @ObservationIgnored private(set) var isFirstLaunch = false
    /// The contact created from the old single channel on this launch, if any.
    @ObservationIgnored private(set) var migratedContactID: Contact.ID?

    /// Called after a contact was added or removed, so the client can resubscribe.
    @ObservationIgnored var onChannelsChange: (() -> Void)?
    @ObservationIgnored var onNameChange: (() -> Void)?

    /// Unix time of the last ntfy message we processed; used to catch up after a restart.
    var lastEventTime: Int? {
        get { defaults.object(forKey: Key.lastEventTime) as? Int }
        set { defaults.set(newValue, forKey: Key.lastEventTime) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let id = defaults.string(forKey: Key.clientID) {
            clientID = id
        } else {
            clientID = UUID().uuidString
            defaults.set(clientID, forKey: Key.clientID)
            isFirstLaunch = true
        }

        name = defaults.string(forKey: Key.name)
            ?? NSFullUserName().split(separator: " ").first.map(String.init)
            ?? ""
        snoozedUntil = defaults.object(forKey: Key.snoozedUntil) as? Date

        if let data = defaults.data(forKey: Key.contacts), let stored = Contact.decodeList(data) {
            contacts = stored
        } else if let legacy = defaults.string(forKey: Key.legacyChannel).flatMap(Channel.init(string:)) {
            let migrated = Contact.migrated(from: legacy)
            contacts = [migrated]
            migratedContactID = migrated.id
            // The legacy key stays, so an older Kufi build still finds its channel.
            defaults.set(Contact.encodeList(contacts), forKey: Key.contacts)
        } else {
            contacts = []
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

    // MARK: - Contacts

    func contact(_ id: Contact.ID) -> Contact? {
        contacts.first { $0.id == id }
    }

    func contact(on channel: Channel) -> Contact? {
        contacts.first { $0.channel == channel }
    }

    func addContact(_ contact: Contact) {
        guard self.contact(on: contact.channel) == nil else { return }
        contacts.append(contact)
    }

    func updateContact(_ id: Contact.ID, _ change: (inout Contact) -> Void) {
        guard let index = contacts.firstIndex(where: { $0.id == id }) else { return }
        var contact = contacts[index]
        change(&contact)
        if contact != contacts[index] { contacts[index] = contact }
    }

    func removeContact(_ id: Contact.ID) {
        contacts.removeAll { $0.id == id }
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
