import Foundation
import KufiCore
import Observation

/// Asks GitHub for the latest release when Kufi starts and about once a day after that, and
/// whenever you ask it to in the settings. Automatic checks fail silently: the hint is a
/// nicety, and the next check comes soon enough.
@MainActor
@Observable
final class UpdateChecker {
    enum ManualCheck {
        case idle
        case checking
        case failed
    }

    /// The latest release from the last successful check, newer or not.
    private(set) var latest: LatestRelease?
    /// The check started with "Check Now"; a successful one ends up in `latest`.
    private(set) var manualCheck: ManualCheck = .idle

    /// Development builds never check: they have no version to compare.
    var canCheck: Bool { current != nil }

    @ObservationIgnored private let current: AppVersion?
    @ObservationIgnored private var lastSuccess: Date?
    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private var schedule: Task<Void, Never>?
    @ObservationIgnored private var inFlight: Task<Void, Never>?

    // Right after wake the network may not be back yet; automatic checks wait for it a little.
    @ObservationIgnored private let session = makeSession(waitsForConnectivity: true)
    // Someone is watching a manual check, so it says right away when there's no network.
    @ObservationIgnored private let manualSession = makeSession(waitsForConnectivity: false)

    private static func makeSession(waitsForConnectivity: Bool) -> URLSession {
        // Ephemeral: no cookies or cache, so the request carries nothing about this Mac.
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.waitsForConnectivity = waitsForConnectivity
        config.timeoutIntervalForResource = 120
        // GitHub requires a User-Agent; the default one would include the macOS version.
        config.httpAdditionalHeaders = ["User-Agent": "Kufi", "Accept": "application/vnd.github+json"]
        return URLSession(configuration: config)
    }

    init(current: AppVersion?) {
        self.current = current
    }

    /// Starts (or stops) checking automatically.
    func setEnabled(_ enabled: Bool) {
        schedule?.cancel()
        schedule = nil
        cancelAutomaticCheck()
        guard enabled, canCheck else {
            // Turning it off also takes back the hint.
            latest = nil
            lastSuccess = nil
            lastAttempt = nil
            return
        }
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
        guard schedule != nil, inFlight == nil, manualCheck != .checking,
              UpdateCheck.isDue(lastSuccess: lastSuccess, lastAttempt: lastAttempt, now: .now)
        else { return }
        lastAttempt = .now
        inFlight = Task { [weak self] in
            guard let self else { return }
            let release = await fetch(with: session)
            // Turned off or replaced meanwhile; a newer check may already be running.
            guard !Task.isCancelled else { return }
            inFlight = nil
            if let release { succeeded(with: release) }
        }
    }

    /// Checks right away, even if automatic checks are off or not due yet.
    func checkNow() {
        guard canCheck, manualCheck != .checking else { return }
        // It may be waiting for the network, and its answer would be the same.
        cancelAutomaticCheck()
        manualCheck = .checking
        Task {
            if let release = await fetch(with: manualSession) {
                succeeded(with: release)
                manualCheck = .idle
            } else {
                manualCheck = .failed
            }
        }
    }

    private func succeeded(with release: LatestRelease) {
        lastSuccess = .now
        // Also clears an earlier "couldn't check", which no longer matters.
        if manualCheck == .failed { manualCheck = .idle }
        if release != latest { latest = release }
    }

    private func cancelAutomaticCheck() {
        inFlight?.cancel()
        inFlight = nil
    }

    private func fetch(with session: URLSession) async -> LatestRelease? {
        guard let (data, response) = try? await session.data(from: UpdateCheck.latestReleaseURL),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return LatestRelease.parse(data)
    }

    #if DEBUG
    func debugSetLatest(_ release: LatestRelease) {
        latest = release
    }

    func debugSetManualCheck(_ state: ManualCheck) {
        manualCheck = state
    }
    #endif
}
