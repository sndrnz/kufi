import Foundation

/// A released version such as `0.2.0`. Builds between tags (`0.1.1-3-gabc1234`) and
/// other development versions don't parse, so they're never compared.
public struct AppVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let components: [Int]

    /// Accepts `1.2.3`, `1.2` or `1`, with an optional leading `v`.
    public init?(_ string: String) {
        var text = Substring(string.trimmingCharacters(in: .whitespaces))
        if text.first == "v" { text = text.dropFirst() }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        var components: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isASCII), part.allSatisfy(\.isNumber),
                  let number = Int(part) else { return nil }
            components.append(number)
        }
        // 1.2 == 1.2.0
        while components.count < 3 { components.append(0) }
        self.components = components
        self.description = parts.joined(separator: ".")
    }

    public let description: String

    public static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
        lhs.components == rhs.components
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(components)
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        lhs.components.lexicographicallyPrecedes(rhs.components)
    }
}

/// What's new in each version, parsed from `CHANGELOG.md`:
///
///     ## Unreleased
///     - Something people will notice.
///
///     ## 0.2.0
///     - A new feature, with **Markdown** and [links](https://example.com).
///       Indented lines continue the item above.
///
/// Anything before the first `## ` heading is ignored, and so are lines that aren't
/// list items (including `###` subheadings). `scripts/release-notes.sh` reads the same
/// format for the GitHub release.
public struct ReleaseNotes: Equatable, Sendable {
    public struct Release: Equatable, Sendable, Identifiable {
        /// `nil` for the "Unreleased" section.
        public let version: AppVersion?
        public let items: [String]

        public init(version: AppVersion?, items: [String]) {
            self.version = version
            self.items = items
        }

        public var id: String { version?.description ?? "unreleased" }
    }

    /// In file order, which is newest first.
    public let releases: [Release]
    /// Headings that are neither "Unreleased" nor a version, e.g. `## Next`.
    public let invalidHeadings: [String]

    public init(releases: [Release], invalidHeadings: [String] = []) {
        self.releases = releases
        self.invalidHeadings = invalidHeadings
    }

    public static func parse(_ markdown: String) -> ReleaseNotes {
        var releases: [Release] = []
        var invalid: [String] = []
        var section: (version: AppVersion?, lines: [String])?

        func finishSection() {
            if let section { releases.append(Release(version: section.version, items: listItems(in: section.lines))) }
            section = nil
        }

        for rawLine in markdown.components(separatedBy: .newlines) {
            if rawLine.hasPrefix("## ") {
                finishSection()
                let heading = rawLine.dropFirst(3).trimmingCharacters(in: .whitespaces)
                if heading.caseInsensitiveCompare("Unreleased") == .orderedSame {
                    section = (nil, [])
                } else if let version = AppVersion(heading) {
                    section = (version, [])
                } else {
                    invalid.append(heading)
                }
                continue
            }
            if rawLine.hasPrefix("# ") {
                finishSection()
                continue
            }
            section?.lines.append(rawLine)
        }
        finishSection()
        return ReleaseNotes(releases: releases, invalidHeadings: invalid)
    }

    /// The `- ` and `* ` items in a section's lines, with indented lines joined to the item
    /// above. Shared with the GitHub release notes, which come from the same sections.
    static func listItems(in lines: [String]) -> [String] {
        var items: [String] = []
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if rawLine.hasPrefix("- ") || rawLine.hasPrefix("* ") {
                items.append(line.dropFirst(2).trimmingCharacters(in: .whitespaces))
            } else if rawLine.first?.isWhitespace == true, !items.isEmpty {
                items[items.count - 1] += " " + line
            }
        }
        return items
    }

    public func release(_ version: AppVersion) -> Release? {
        releases.first { $0.version == version }
    }

    /// What the settings show for the running version: releases up to and including it,
    /// newest first. A development build (`current == nil`) also shows "Unreleased".
    public func shown(for current: AppVersion?, limit: Int) -> [Release] {
        let matching = releases.filter { release in
            guard !release.items.isEmpty else { return false }
            guard let current else { return true }
            return release.version.map { $0 <= current } ?? false
        }
        return Array(matching.prefix(limit))
    }

    /// Releases with notes that are newer than the version whose notes were last seen, up to
    /// the running one. With no version seen yet, that's everything up to the running one.
    public func unseen(since lastSeen: AppVersion?, upTo current: AppVersion) -> [Release] {
        releases.filter { release in
            guard let version = release.version, !release.items.isEmpty, version <= current else { return false }
            return lastSeen.map { version > $0 } ?? true
        }
    }
}
