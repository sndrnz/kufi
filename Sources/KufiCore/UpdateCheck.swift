import Foundation

/// The newest Kufi release on GitHub, from `GET /repos/sndrnz/kufi/releases/latest`.
public struct LatestRelease: Equatable, Sendable {
    public let version: AppVersion
    /// The release page, for its full notes.
    public let url: URL
    /// The items under `## What's New` in the release body: the CHANGELOG.md section the
    /// release workflow puts first. Empty for releases from before that.
    public let notes: [String]

    public init(version: AppVersion, url: URL, notes: [String]) {
        self.version = version
        self.url = url
        self.notes = notes
    }

    private struct Response: Decodable {
        let tag_name: String
        let html_url: String?
        let body: String?
        let draft: Bool?
        let prerelease: Bool?
    }

    /// `nil` unless it's a published release with a version tag such as `v0.3.0`.
    public static func parse(_ data: Data) -> LatestRelease? {
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              response.draft != true, response.prerelease != true,
              let version = AppVersion(response.tag_name)
        else { return nil }
        // The link opens in the browser, so only accept a GitHub page.
        let url = response.html_url.flatMap(URL.init(string:))
            .flatMap { $0.scheme == "https" && $0.host() == "github.com" ? $0 : nil }
            ?? UpdateCheck.releasesPage
        return LatestRelease(version: version, url: url, notes: whatsNew(in: response.body ?? ""))
    }

    /// The list items from `## What's New` up to the next `## ` heading (GitHub's generated
    /// "What's Changed" list of pull requests).
    static func whatsNew(in body: String) -> [String] {
        var lines: [String]?
        for line in body.components(separatedBy: .newlines) {
            if line.hasPrefix("## ") {
                if lines != nil { break }
                let heading = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: "’", with: "'")
                if heading.caseInsensitiveCompare("What's New") == .orderedSame { lines = [] }
                continue
            }
            lines?.append(line)
        }
        return ReleaseNotes.listItems(in: lines ?? [])
    }
}

/// When to ask GitHub for a newer version, and whether to point it out.
public enum UpdateCheck {
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/sndrnz/kufi/releases/latest")!
    public static let releasesPage = URL(string: "https://github.com/sndrnz/kufi/releases")!
    /// Releases are rare, so once a day is plenty.
    public static let interval: TimeInterval = 24 * 3600
    /// After a failed check (offline, rate limited), try again sooner than a day.
    public static let retryInterval: TimeInterval = 3600

    /// Due a day after the last successful check, but at most once an hour, so failing
    /// checks don't hammer GitHub.
    public static func isDue(lastSuccess: Date?, lastAttempt: Date?, now: Date) -> Bool {
        if let lastAttempt, now.timeIntervalSince(lastAttempt) < retryInterval { return false }
        guard let lastSuccess else { return true }
        return now.timeIntervalSince(lastSuccess) >= interval
    }

    /// Whether `latest` is newer than the running version. Development builds
    /// (`current == nil`) never are.
    public static func isNewer(_ latest: LatestRelease, than current: AppVersion?) -> Bool {
        guard let current else { return false }
        return latest.version > current
    }

    /// Whether the menu bar panel points to `latest`: it's newer, and newer than the version
    /// that was dismissed, so dismissing lasts until the next release.
    public static func showsHint(for latest: LatestRelease, current: AppVersion?, dismissed: AppVersion?) -> Bool {
        guard isNewer(latest, than: current) else { return false }
        return dismissed.map { latest.version > $0 } ?? true
    }
}
