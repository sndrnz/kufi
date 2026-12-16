import Foundation
import KufiCore
import Observation

/// Asks GitHub for the latest release when Kufi starts and about once a day after that.
/// Failures are silent: the hint is a nicety, and the next check comes soon enough.
@MainActor
@Observable
final class UpdateChecker {
    /// The latest release from the last successful check, newer or not.
    private(set) var latest: LatestRelease?

    @ObservationIgnored private let current: AppVersion?
    @ObservationIgnored private var lastSuccess: Date?
    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private var schedule: Task<Void, Never>?
    @ObservationIgnored private var inFlight: Task<Void, Never>?

    @ObservationIgnored private let session: URLSession = {
        // Ephemeral: no cookies or cache, so the request carries nothing about this Mac.
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        // Right after wake the network may not be back yet; wait for it a little.
        config.waitsForConnectivity = true
        config.timeoutIntervalForResource = 120
        // GitHub requires a User-Agent; the default one would include the macOS version.
        config.httpAdditionalHeaders = ["User-Agent": "Kufi", "Accept": "application/vnd.github+json"]
        return URLSession(configuration: config)
    }()

    init(current: AppVersion?) {
        self.current = current
    }

    /// Starts (or stops) checking. Development builds never check: they have no version
    /// to compare.
    func setEnabled(_ enabled: Bool) {
        stop()
        guard enabled, current != nil else { return }
        schedule = Task { [weak self] in
            // Every hour, check whether a day has passed: a timer for a whole day wouldn't
            // fire reliably across sleep, and this also retries failed checks.
            while !Task.isCancelled {
                self?.checkIfDue()
                try? await Task.sleep(for: .seconds(UpdateCheck.retryInterval))
            }
        }
    }

    /// Also called after wake, when the hourly loop may have slept through its turn.
    func checkIfDue() {
        guard schedule != nil, inFlight == nil,
              UpdateCheck.isDue(lastSuccess: lastSuccess, lastAttempt: lastAttempt, now: .now)
        else { return }
        lastAttempt = .now
        inFlight = Task { [weak self] in
            guard let self else { return }
            let release = await fetch()
            // Turned off meanwhile; a newer check may already be running.
            guard !Task.isCancelled else { return }
            inFlight = nil
            guard let release else { return }
            lastSuccess = .now
            if release != latest { latest = release }
        }
    }

    private func stop() {
        schedule?.cancel()
        schedule = nil
        inFlight?.cancel()
        inFlight = nil
        latest = nil
        lastSuccess = nil
        lastAttempt = nil
    }

    private func fetch() async -> LatestRelease? {
        guard let (data, response) = try? await session.data(from: UpdateCheck.latestReleaseURL),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return LatestRelease.parse(data)
    }

    #if DEBUG
    func debugSetLatest(_ release: LatestRelease) {
        latest = release
    }
    #endif
}
