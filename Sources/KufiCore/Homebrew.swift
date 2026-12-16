import Foundation

/// Updating Kufi with Homebrew, the way it's installed (see README).
public enum Homebrew {
    public static let cask = "kufi"
    public static let upgradeCommand = "brew upgrade kufi"
    /// Where Homebrew lives on Apple silicon and on Intel.
    static let prefixes = ["/opt/homebrew", "/usr/local"]

    /// The `brew` that installed Kufi, or `nil` if Kufi wasn't installed with Homebrew
    /// (built from source, say), so there's nothing it could upgrade.
    public static func brew(fileExists: (String) -> Bool) -> String? {
        prefixes.first { fileExists("\($0)/bin/brew") && fileExists("\($0)/Caskroom/\(cask)") }
            .map { "\($0)/bin/brew" }
    }

    /// Whether `brew outdated --cask --quiet kufi` lists Kufi, i.e. the tap has a newer
    /// version. Right after a release it may not yet.
    public static func isOutdated(_ output: String) -> Bool {
        output.split(whereSeparator: \.isNewline).contains { line in
            let name = line.trimmingCharacters(in: .whitespaces)
            return name == cask || name.hasSuffix("/\(cask)")
        }
    }

    /// Installs the already downloaded update once Kufi has quit, then reopens it. Runs on
    /// its own, since installing replaces the running app. Waiting for Kufi to quit by
    /// itself means Homebrew doesn't have to quit it (which takes an Apple Event).
    ///
    /// Arguments: `brew`, the app to reopen, the file for the exit status, Kufi's pid.
    public static let finishScript = """
        for _ in $(seq 50); do kill -0 "$4" 2>/dev/null || break; sleep 0.2; done
        HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ENV_HINTS=1 "$1" upgrade --cask \(cask)
        echo $? > "$3"
        open "$2"
        """

    /// How the last update went, from the status file `finishScript` writes: `nil` if
    /// there's none, else whether it worked.
    public static func succeeded(status: String?) -> Bool? {
        guard let status else { return nil }
        return status.trimmingCharacters(in: .whitespacesAndNewlines) == "0"
    }
}
