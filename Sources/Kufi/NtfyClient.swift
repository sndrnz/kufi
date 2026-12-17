import Foundation
import KufiCore
import Observation

/// Keeps streaming subscriptions to your home topic and your buddies' topics open (one connection per
/// server, covering all its topics) and publishes messages to them.
///
/// ntfy sends a `keepalive` line every ~45 s, so a request timeout of 90 s doubles as a
/// watchdog: if the connection silently dies (sleep, Wi-Fi switch, VPN) we reconnect.
@MainActor
@Observable
final class NtfyClient {
    enum State: Equatable {
        case idle
        case connecting
        case connected
        case retrying(String)
    }

    /// Combined state of all connections: offline if any of them is.
    var state: State {
        let states = Array(connectionStates.values)
        if states.isEmpty { return .idle }
        if let failed = states.first(where: { if case .retrying = $0 { true } else { false } }) { return failed }
        if states.allSatisfy({ $0 == .connected }) { return .connected }
        return .connecting
    }

    private var connectionStates: [URL: State] = [:]

    /// Called for every message, with the channel it arrived on.
    @ObservationIgnored var onEvent: ((NtfyEvent, Channel) -> Void)?

    @ObservationIgnored private var subscriptions: [Task<Void, Never>] = []
    @ObservationIgnored private var current: [Subscription] = []
    /// ntfy event ids we've already delivered. Catching up by timestamp can replay the
    /// last message, so this keeps replies from popping up twice.
    @ObservationIgnored private var seenIDs: [String] = []

    @ObservationIgnored private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = .infinity
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    /// - Parameter since: ntfy `since` value for the first connection: a unix timestamp
    ///   or a duration like `10m`. Later reconnects resume from the last event received
    ///   on that connection, so nothing is lost while offline.
    func start(channels: [Channel], since: String?) {
        stop()
        current = Self.subscriptions(to: channels)
        for subscription in current {
            connectionStates[subscription.server] = .connecting
            subscriptions.append(Task { [weak self] in
                await self?.run(subscription, since: since)
            })
        }
    }

    /// Restarts only if the set of topics changed.
    func update(channels: [Channel], since: String?) {
        guard Self.subscriptions(to: channels) != current else { return }
        start(channels: channels, since: since)
    }

    private static func subscriptions(to channels: [Channel]) -> [Subscription] {
        #if DEBUG || KUFI_DEV
        Subscription.group(channels.filter { !DummyBuddies.owns($0) })
        #else
        Subscription.group(channels)
        #endif
    }

    func stop() {
        subscriptions.forEach { $0.cancel() }
        subscriptions = []
        current = []
        connectionStates = [:]
    }

    func publish(_ message: KufiMessage, to channel: Channel) async throws {
        #if DEBUG || KUFI_DEV
        if DummyBuddies.owns(channel) {
            try DummyBuddies.receive(message, on: channel) { [weak self] in self?.onEvent?($0, channel) }
            return
        }
        #endif
        var request = URLRequest(url: channel.url)
        request.httpMethod = "POST"
        request.httpBody = Data(message.encoded().utf8)
        // Don't forward to Firebase (Android push); only Kufi listens on this topic.
        request.setValue("no", forHTTPHeaderField: "X-Firebase")
        let (_, response) = try await session.data(for: request)
        try Self.check(response)
    }

    private func run(_ subscription: Subscription, since initialSince: String?) async {
        var since = initialSince
        var backoff: Double = 1
        while !Task.isCancelled {
            do {
                var components = URLComponents(url: subscription.url, resolvingAgainstBaseURL: false)!
                if let since {
                    components.queryItems = [URLQueryItem(name: "since", value: since)]
                }
                let (bytes, response) = try await session.bytes(from: components.url!)
                try Self.check(response)
                guard !Task.isCancelled else { return }
                connectionStates[subscription.server] = .connected
                backoff = 1

                for try await line in bytes.lines {
                    guard !Task.isCancelled else { return }
                    guard let event = NtfyEvent.parse(line: line) else { continue }
                    // Keepalives move the resume point forward too, so a reconnect
                    // doesn't replay hours of old messages.
                    since = String(event.time)
                    guard event.isMessage,
                          let channel = subscription.channel(forTopic: event.topic),
                          markSeen(event.id)
                    else { continue }
                    onEvent?(event, channel)
                }
                // The server closed the stream; loop around and reconnect.
            } catch {
                if Task.isCancelled { return }
                connectionStates[subscription.server] = .retrying(error.localizedDescription)
            }
            try? await Task.sleep(for: .seconds(backoff))
            backoff = min(backoff * 2, 30)
        }
    }

    private func markSeen(_ id: String) -> Bool {
        guard !seenIDs.contains(id) else { return false }
        seenIDs.append(id)
        if seenIDs.count > 200 { seenIDs.removeFirst(seenIDs.count - 200) }
        return true
    }

    private static func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            throw NtfyError.http(http.statusCode)
        }
    }
}

enum NtfyError: LocalizedError {
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .http(429): "Too many requests (ntfy rate limit)"
        case .http(let code): "Server responded with HTTP \(code)"
        }
    }
}
