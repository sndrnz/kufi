import Foundation
import KufiCore
import Observation

/// Keeps a streaming subscription to an ntfy topic open and publishes messages to it.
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

    private(set) var state: State = .idle

    @ObservationIgnored var onEvent: ((NtfyEvent) -> Void)?

    @ObservationIgnored private var subscription: Task<Void, Never>?
    @ObservationIgnored private var lastEventID: String?

    @ObservationIgnored private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = .infinity
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    /// - Parameter since: ntfy `since` value for the first connection: a message id,
    ///   a duration like `10m`, or a unix timestamp. Later reconnects resume from the
    ///   last received message so nothing is lost while offline.
    func start(channel: Channel, since: String?) {
        stop()
        lastEventID = since
        state = .connecting
        subscription = Task { [weak self] in
            await self?.run(channel: channel)
        }
    }

    func stop() {
        subscription?.cancel()
        subscription = nil
        state = .idle
    }

    func publish(_ message: KufiMessage, to channel: Channel) async throws {
        var request = URLRequest(url: channel.url)
        request.httpMethod = "POST"
        request.httpBody = Data(message.encoded().utf8)
        // Don't forward to Firebase (Android push); only Kufi listens on this topic.
        request.setValue("no", forHTTPHeaderField: "X-Firebase")
        let (_, response) = try await session.data(for: request)
        try Self.check(response)
    }

    private func run(channel: Channel) async {
        var backoff: Double = 1
        while !Task.isCancelled {
            do {
                var components = URLComponents(url: channel.subscribeURL, resolvingAgainstBaseURL: false)!
                if let since = lastEventID {
                    components.queryItems = [URLQueryItem(name: "since", value: since)]
                }
                let (bytes, response) = try await session.bytes(from: components.url!)
                try Self.check(response)
                state = .connected
                backoff = 1

                for try await line in bytes.lines {
                    guard let event = NtfyEvent.parse(line: line), event.isMessage else { continue }
                    lastEventID = event.id
                    onEvent?(event)
                }
                // The server closed the stream; loop around and reconnect.
            } catch {
                if Task.isCancelled { return }
                state = .retrying(error.localizedDescription)
            }
            try? await Task.sleep(for: .seconds(backoff))
            backoff = min(backoff * 2, 30)
        }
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
