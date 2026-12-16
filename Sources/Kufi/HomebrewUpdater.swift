import AppKit
import Foundation
import KufiCore
import Observation

/// Runs `brew upgrade kufi` for you. First, while Kufi keeps running, it updates the tap
/// and downloads the new version, so most problems show up right away. Then a detached
/// script installs it once Kufi has quit, and reopens Kufi.
@MainActor
@Observable
final class HomebrewUpdater {
    enum State: Equatable {
        case idle
        case updating
        case failed(String)
    }

    private(set) var state: State = .idle
    /// `nil` unless this Kufi was installed with Homebrew (and isn't a dev build, whose
    /// bundle Homebrew doesn't know).
    @ObservationIgnored private(set) var brew: String?

    var canUpdate: Bool { brew != nil }

    /// Homebrew's output, for when something goes wrong.
    static let logURL = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Logs/Kufi/update.log")
    /// Where the detached script leaves its exit status for the reopened Kufi.
    private static let statusURL = logURL.deletingLastPathComponent().appending(path: "update-status")

    init(bundle: Bundle = .main) {
        if bundle.bundleIdentifier == "dev.sndrnz.Kufi" {
            brew = Homebrew.brew(fileExists: FileManager.default.fileExists(atPath:))
        }
        let status = try? String(contentsOf: Self.statusURL, encoding: .utf8)
        try? FileManager.default.removeItem(at: Self.statusURL)
        if Homebrew.succeeded(status: status) == false {
            state = .failed("Couldn't install the update")
        }
    }

    func update() {
        guard let brew, state != .updating else { return }
        state = .updating
        Task {
            do {
                try FileManager.default.createDirectory(at: Self.logURL.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: Self.logURL.path, contents: nil)
                let log = try FileHandle(forWritingTo: Self.logURL)
                defer { try? log.close() }

                // Without this, Homebrew may not know about the release yet. A broken
                // unrelated tap can make it fail, which needn't stop us.
                _ = try await Self.run(brew, ["update"], output: log)
                let outdated = Pipe()
                _ = try await Self.run(brew, ["outdated", "--cask", "--quiet", Homebrew.cask], output: outdated)
                let listed = String(decoding: try outdated.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
                guard Homebrew.isOutdated(listed) else {
                    state = .failed("Not on Homebrew yet, try again later")
                    return
                }
                guard try await Self.run(brew, ["fetch", "--cask", Homebrew.cask], output: log) == 0 else {
                    state = .failed("Couldn't download the update")
                    return
                }
                try finish(with: brew)
                NSApp.terminate(nil)
            } catch {
                state = .failed("Couldn't run Homebrew")
            }
        }
    }

    func showLog() {
        NSWorkspace.shared.open(Self.logURL)
    }

    /// Starts `Homebrew.finishScript` in its own session, so it outlives Kufi.
    private func finish(with brew: String) throws {
        let args = ["/bin/sh", "-c", Homebrew.finishScript, "kufi-update",
                    brew, Bundle.main.bundlePath, Self.statusURL.path, "\(getpid())"]
        var argv: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID))

        var files: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&files)
        defer { posix_spawn_file_actions_destroy(&files) }
        posix_spawn_file_actions_addopen(&files, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&files, 1, Self.logURL.path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        posix_spawn_file_actions_adddup2(&files, 1, 2)

        var pid: pid_t = 0
        let result = posix_spawn(&pid, "/bin/sh", &files, &attributes, &argv, environ)
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: result) ?? .EINVAL) }
    }

    /// Runs `brew` without input (so a password prompt fails instead of hanging).
    private nonisolated static func run(_ brew: String, _ arguments: [String], output: Any) async throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: brew)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        environment["HOMEBREW_NO_ENV_HINTS"] = "1"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output is Pipe ? FileHandle.nullDevice : output
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    #if DEBUG
    func debugPretend(brew: String?, state: State) {
        self.brew = brew
        self.state = state
    }
    #endif
}
