import AppKit
import KufiCore
import Observation

/// Persistent settings, stored in UserDefaults.
@MainActor
@Observable
final class AppSettings {
    private enum Key {
        static let name = "name"
        static let buddies = "buddies"
        static let identity = "identity"
        /// Optional self-hosted ntfy server for your own link (`defaults write dev.sndrnz.Kufi server …`).
        static let server = "server"
        /// The single shared channel from before buddies; migrated on first launch.
        static let legacyChannel = "channel"
        static let clientID = "clientID"
        static let lastEventTime = "lastEventTime"
        static let snoozedUntil = "snoozedUntil"
        static let quietHoursEnabled = "quietHoursEnabled"
        static let availableFrom = "availableFrom"
        static let availableTo = "availableTo"
        static let availableDays = "availableDays"
        static let resumedUntil = "resumedUntil"
        static let handledRequests = "handledRequests"
        static let history = "history"
        static let recentCount = "recentCount"
        static let lastSeenVersion = "lastSeenVersion"
        static let checkForUpdates = "checkForUpdates"
        static let dismissedUpdate = "dismissedUpdate"
        static let accentTheme = "accentTheme"
        static let buddyColorPopups = "buddyColorPopups"
        static let menuBarSymbol = "menuBarSymbol"
        static let countdownSymbol = "countdownSymbol"
        static let countdownFormat = "countdownFormat"
        static let popupPosition = "popupPosition"
        static let popupScreen = "popupScreen"
        static let shakeStyle = "shakeStyle"
        static let requestSound = "requestSound"
        static let repeatRequestSound = "repeatRequestSound"
        static let playAnswerSounds = "playAnswerSounds"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var name: String {
        didSet {
            defaults.set(name, forKey: Key.name)
            onNameChange?()
        }
    }

    private(set) var buddies: [Buddy] {
        didSet {
            defaults.set(Buddy.encodeList(buddies), forKey: Key.buddies)
            if buddies.map(\.channel) != oldValue.map(\.channel) { onChannelsChange?() }
        }
    }

    // MARK: Snooze and quiet hours

    /// Snoozed by hand.
    var snoozedUntil: Date? {
        didSet {
            defaults.set(snoozedUntil, forKey: Key.snoozedUntil)
            onSnoozeChange?()
        }
    }

    var quietHoursEnabled: Bool {
        didSet {
            defaults.set(quietHoursEnabled, forKey: Key.quietHoursEnabled)
            // Resuming was about the quiet period as it was then.
            resumedUntil = nil
        }
    }

    var quietHours: QuietHours {
        didSet {
            guard quietHours != oldValue else { return }
            defaults.set(quietHours.availableFrom, forKey: Key.availableFrom)
            defaults.set(quietHours.availableTo, forKey: Key.availableTo)
            defaults.set(quietHours.availableDays.sorted(), forKey: Key.availableDays)
            resumedUntil = nil
        }
    }

    /// Set by "Resume" during quiet hours, until that quiet period ends.
    var resumedUntil: Date? {
        didSet {
            defaults.set(resumedUntil, forKey: Key.resumedUntil)
            onSnoozeChange?()
        }
    }

    /// Everything above in one, to find out whether it's quiet.
    var snoozeSchedule: SnoozeSchedule {
        SnoozeSchedule(snoozedUntil: snoozedUntil, quietHours: quietHoursEnabled ? quietHours : nil,
                       resumedUntil: resumedUntil)
    }

    // MARK: -

    /// How many events the menu bar panel shows under "Recent"; 0 hides the list.
    var recentCount: Int {
        didSet { defaults.set(recentCount, forKey: Key.recentCount) }
    }

    /// Ask GitHub about once a day whether there's a newer version.
    var checkForUpdates: Bool {
        didSet {
            defaults.set(checkForUpdates, forKey: Key.checkForUpdates)
            onCheckForUpdatesChange?()
        }
    }

    /// The newest version whose update hint was dismissed; the next release shows it again.
    var dismissedUpdate: AppVersion? {
        didSet { defaults.set(dismissedUpdate?.description, forKey: Key.dismissedUpdate) }
    }

    // MARK: Appearance

    var accentTheme: AccentTheme {
        didSet { defaults.set(accentTheme.rawValue, forKey: Key.accentTheme) }
    }

    /// Popups about a buddy use that buddy's color instead of the accent color.
    var buddyColorPopups: Bool {
        didSet { defaults.set(buddyColorPopups, forKey: Key.buddyColorPopups) }
    }

    var menuBarSymbol: MenuBarSymbol {
        didSet { defaults.set(menuBarSymbol.rawValue, forKey: Key.menuBarSymbol) }
    }

    var countdownSymbol: CountdownSymbol {
        didSet { defaults.set(countdownSymbol.rawValue, forKey: Key.countdownSymbol) }
    }

    var countdownFormat: CountdownFormat {
        didSet {
            defaults.set(countdownFormat.rawValue, forKey: Key.countdownFormat)
            onCountdownFormatChange?()
        }
    }

    var popupPosition: PopupPosition {
        didSet { defaults.set(popupPosition.rawValue, forKey: Key.popupPosition) }
    }

    var popupScreen: PopupScreen {
        didSet { defaults.set(popupScreen.rawValue, forKey: Key.popupScreen) }
    }

    var shakeStyle: ShakeStyle {
        didSet { defaults.set(shakeStyle.rawValue, forKey: Key.shakeStyle) }
    }

    var requestSound: PopupSound {
        didSet { defaults.set(requestSound.rawValue, forKey: Key.requestSound) }
    }

    /// Play the sound again with every reminder, not just when the request arrives.
    var repeatRequestSound: Bool {
        didSet { defaults.set(repeatRequestSound, forKey: Key.repeatRequestSound) }
    }

    /// For answers and when it's time for coffee.
    var playAnswerSounds: Bool {
        didSet { defaults.set(playAnswerSounds, forKey: Key.playAnswerSounds) }
    }

    // MARK: -

    static let recentCountOptions = [0, 3, 5, 10, 15]
    static let defaultRecentCount = 5

    /// Every coffee event, newest first.
    private(set) var history: CoffeeHistory {
        didSet { defaults.set(history.encoded(), forKey: Key.history) }
    }

    /// Random id per installation, so we can ignore our own messages on the topic.
    @ObservationIgnored let clientID: String
    @ObservationIgnored let identity: Identity
    /// Where your own link (home channel) lives.
    @ObservationIgnored let server: URL

    /// True on the very first launch, so the settings open on the Coffee Buddies tab.
    @ObservationIgnored private(set) var isFirstLaunch = false
    /// The buddy created from the old single channel on this launch, if any.
    @ObservationIgnored private(set) var migratedBuddyID: Buddy.ID?

    /// Called after a buddy was added or removed, so the client can resubscribe.
    @ObservationIgnored var onChannelsChange: (() -> Void)?
    @ObservationIgnored var onNameChange: (() -> Void)?
    @ObservationIgnored var onCheckForUpdatesChange: (() -> Void)?
    @ObservationIgnored var onCountdownFormatChange: (() -> Void)?
    /// Called after a change to anything in `snoozeSchedule`.
    @ObservationIgnored var onSnoozeChange: (() -> Void)?

    /// The newest version whose release notes were shown (or that was freshly installed).
    /// Missing for installs from before What's New, which counts as nothing seen yet.
    var lastSeenVersion: AppVersion? {
        get { defaults.string(forKey: Key.lastSeenVersion).flatMap(AppVersion.init) }
        set { defaults.set(newValue?.description, forKey: Key.lastSeenVersion) }
    }

    /// Unix time of the last ntfy message we processed; used to catch up after a restart.
    var lastEventTime: Int? {
        get { defaults.object(forKey: Key.lastEventTime) as? Int }
        set { defaults.set(newValue, forKey: Key.lastEventTime) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        /// The stored choice, or the default if there's none (or one this version doesn't know).
        func choice<T: RawRepresentable<String>>(_ key: String, default fallback: T) -> T {
            defaults.string(forKey: key).flatMap { T(rawValue: $0) } ?? fallback
        }

        if let id = defaults.string(forKey: Key.clientID) {
            clientID = id
        } else {
            clientID = UUID().uuidString
            defaults.set(clientID, forKey: Key.clientID)
            isFirstLaunch = true
        }

        if let data = defaults.data(forKey: Key.identity), let stored = Identity(rawRepresentation: data) {
            identity = stored
        } else {
            identity = Identity()
            defaults.set(identity.rawRepresentation, forKey: Key.identity)
        }

        server = defaults.string(forKey: Key.server)
            .flatMap { URL(string: $0.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))) }
            .flatMap { ["http", "https"].contains($0.scheme?.lowercased()) ? $0 : nil }
            ?? Channel.defaultServer

        name = defaults.string(forKey: Key.name)
            ?? NSFullUserName().split(separator: " ").first.map(String.init)
            ?? ""
        snoozedUntil = defaults.object(forKey: Key.snoozedUntil) as? Date
        quietHoursEnabled = defaults.bool(forKey: Key.quietHoursEnabled)
        quietHours = if let from = defaults.object(forKey: Key.availableFrom) as? Int,
                        let to = defaults.object(forKey: Key.availableTo) as? Int,
                        let days = defaults.object(forKey: Key.availableDays) as? [Int],
                        let stored = QuietHours(validFrom: from, to: to, days: days) {
            stored
        } else {
            .standard
        }
        resumedUntil = defaults.object(forKey: Key.resumedUntil) as? Date
        history = defaults.data(forKey: Key.history).flatMap(CoffeeHistory.decode) ?? CoffeeHistory()
        recentCount = (defaults.object(forKey: Key.recentCount) as? Int)
            .flatMap { Self.recentCountOptions.contains($0) ? $0 : nil }
            ?? Self.defaultRecentCount
        checkForUpdates = defaults.object(forKey: Key.checkForUpdates) as? Bool ?? true
        dismissedUpdate = defaults.string(forKey: Key.dismissedUpdate).flatMap(AppVersion.init)
        accentTheme = choice(Key.accentTheme, default: .coffee)
        buddyColorPopups = defaults.object(forKey: Key.buddyColorPopups) as? Bool ?? true
        menuBarSymbol = choice(Key.menuBarSymbol, default: .cup)
        countdownSymbol = choice(Key.countdownSymbol, default: .timer)
        countdownFormat = choice(Key.countdownFormat, default: .hybrid)
        popupPosition = choice(Key.popupPosition, default: .center)
        popupScreen = choice(Key.popupScreen, default: .pointer)
        shakeStyle = choice(Key.shakeStyle, default: .normal)
        requestSound = choice(Key.requestSound, default: .glass)
        repeatRequestSound = defaults.object(forKey: Key.repeatRequestSound) as? Bool ?? true
        playAnswerSounds = defaults.object(forKey: Key.playAnswerSounds) as? Bool ?? true

        if let data = defaults.data(forKey: Key.buddies), let stored = Buddy.decodeList(data) {
            buddies = stored
        } else if let legacy = defaults.string(forKey: Key.legacyChannel).flatMap(Channel.init(string:)) {
            let migrated = Buddy.migrated(from: legacy)
            buddies = [migrated]
            migratedBuddyID = migrated.id
            // The legacy key stays, so an older Kufi build still finds its channel.
            defaults.set(Buddy.encodeList(buddies), forKey: Key.buddies)
        } else {
            buddies = []
        }
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Your coffee buddy" : trimmed
    }

    /// Where others send "add me" messages.
    var homeChannel: Channel { identity.homeChannel(server: server) }

    /// The link you give to people (includes your name as a hint).
    var buddyLink: BuddyLink {
        BuddyLink(identity: identity, server: server, name: name)
    }

    // MARK: - Buddies

    func buddy(_ id: Buddy.ID) -> Buddy? {
        buddies.first { $0.id == id }
    }

    func buddy(on channel: Channel) -> Buddy? {
        buddies.first { $0.channel == channel }
    }

    func buddy(withKey key: Data) -> Buddy? {
        buddies.first { $0.peerKey == key }
    }

    func addBuddy(_ buddy: Buddy) {
        guard self.buddy(on: buddy.channel) == nil else { return }
        buddies.append(buddy)
    }

    func updateBuddy(_ id: Buddy.ID, _ change: (inout Buddy) -> Void) {
        guard let index = buddies.firstIndex(where: { $0.id == id }) else { return }
        var buddy = buddies[index]
        change(&buddy)
        if buddy != buddies[index] { buddies[index] = buddy }
    }

    /// The colors for a popup: the buddy's own, if it's about one who has a color.
    func popupTheme(for id: Buddy.ID?) -> AccentTheme {
        guard buddyColorPopups, let buddy = id.flatMap(buddy) else { return accentTheme }
        return buddy.theme ?? accentTheme
    }

    func removeBuddy(_ id: Buddy.ID) {
        buddies.removeAll { $0.id == id }
    }

    // MARK: - History

    func record(_ event: CoffeeEvent) {
        history.record(event)
    }

    func reassignHistory(from old: Buddy.ID, to new: Buddy.ID) {
        history.reassign(from: old, to: new)
    }

    #if DEBUG
    func debugSetHistory(_ events: [CoffeeEvent]) {
        history = CoffeeHistory(events: events)
    }
    #endif

    /// Remembers a message id (requests, adds, byes) so it's never acted on twice, even
    /// across restarts: ntfy replays messages when catching up, and a replayed `add` or
    /// `bye` must not undo what happened since. Kept longer than ntfy's 12 h cache.
    /// Returns `false` if the message was already handled.
    func markHandled(_ requestID: String) -> Bool {
        var handled = defaults.dictionary(forKey: Key.handledRequests) as? [String: Double] ?? [:]
        let now = Date.now.timeIntervalSince1970
        handled = handled.filter { now - $0.value < 24 * 3600 }
        guard handled[requestID] == nil else { return false }
        handled[requestID] = now
        defaults.set(handled, forKey: Key.handledRequests)
        return true
    }
}
