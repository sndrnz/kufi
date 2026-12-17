import AppKit
import KufiCore
import SwiftUI

/// Settings → What's New: the notes for this version and the two before it, from CHANGELOG.md,
/// and a newer version's notes from its GitHub release once one is out.
struct WhatsNewSettingsPane: View {
    @Environment(CoffeeModel.self) private var model

    static let releasesURL = URL(string: "https://github.com/sndrnz/kufi/releases")!
    /// About as tall as the other tabs, however long the notes are.
    private static let maxHeight: CGFloat = 520

    var body: some View {
        ScrollView {
            SettingsPane {
                if let update = model.availableUpdate {
                    AvailableUpdateSection(update: update)
                }
                if model.releaseNotes.isEmpty {
                    SettingsSection("What's New") {
                        SettingsRow("No release notes in this build") { EmptyView() }
                    }
                }
                ForEach(model.releaseNotes) { release in
                    SettingsSection(title(for: release)) {
                        SettingsBlock {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(Array(release.items.enumerated()), id: \.offset) { _, item in
                                    ReleaseNoteItem(markdown: item)
                                }
                            }
                        }
                    }
                }
                HStack {
                    Spacer()
                    Link("All Releases on GitHub", destination: Self.releasesURL)
                        .font(.callout)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        // As tall as the notes, up to the limit; from there on they scroll.
        .frame(maxHeight: Self.maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { model.markReleaseNotesSeen() }
    }

    private func title(for release: ReleaseNotes.Release) -> String {
        guard let version = release.version else { return "Unreleased" }
        return version == model.version ? "Kufi \(version) (this version)" : "Kufi \(version)"
    }
}

/// The newer version's notes and how to get it.
private struct AvailableUpdateSection: View {
    let update: LatestRelease

    var body: some View {
        SettingsSection("Kufi \(update.version) is available") {
            if update.notes.isEmpty {
                // Releases from before the notes were added to the release body.
                SettingsRow("Release notes", subtitle: "On GitHub") {
                    Link("Open", destination: update.url)
                }
            } else {
                SettingsBlock {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(update.notes.enumerated()), id: \.offset) { _, item in
                            ReleaseNoteItem(markdown: item)
                        }
                    }
                }
            }
            SettingsDivider()
            HomebrewUpdateRow()
        }
    }
}

/// Update right here, or copy the command for Terminal.
private struct HomebrewUpdateRow: View {
    @Environment(CoffeeModel.self) private var model

    var body: some View {
        let homebrew = model.homebrew
        SettingsRow("Update with Homebrew", subtitle: subtitle) {
            HStack(spacing: 8) {
                if homebrew.state == .updating {
                    ProgressView().controlSize(.small)
                }
                CopyButton(title: "Copy Command", text: Homebrew.upgradeCommand)
                if homebrew.canUpdate {
                    Button("Update") { homebrew.update() }
                        .buttonStyle(.borderedProminent)
                        .accentTint()
                        .disabled(homebrew.state == .updating)
                        .help("Runs \(Homebrew.upgradeCommand); Kufi reopens when it's done")
                }
            }
        } below: {
            if case .failed(let message) = homebrew.state {
                UpdateFailure(message: message) { homebrew.showLog() }
            }
        }
    }

    private var subtitle: String {
        model.homebrew.state == .updating ? "Updating, Kufi reopens when it's done…" : Homebrew.upgradeCommand
    }
}

private struct UpdateFailure: View {
    let message: String
    let onShowLog: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            // Plain rather than `.link`, which the menu bar panel's snapshot can't draw.
            Button("Show Log", action: onShowLog)
                .buttonStyle(.plain)
                .foregroundStyle(Color(nsColor: .linkColor))
        }
        .font(.caption)
    }
}

private struct ReleaseNoteItem: View {
    let markdown: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
                .foregroundStyle(.secondary)
            Text(attributed)
                .accentTint()
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Inline Markdown (bold, code, links); falls back to the plain text.
    private var attributed: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
    }
}

/// In the menu bar panel after an update, until the notes were opened or dismissed.
struct WhatsNewBanner: View {
    let version: AppVersion
    let onShow: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            BadgeView(badge: .whatsNew, size: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text("Updated to Kufi \(version.description)")
                    .font(.subheadline.weight(.semibold))
                Text("See what's new")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Show", action: onShow)
                .buttonStyle(CapsuleButtonStyle())
                .fixedSize()
            Button(action: onDismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(IconButtonStyle())
            .help("Dismiss")
        }
        .padding(10)
        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 12, style: .continuous))
    }
}

/// In the menu bar panel while a newer version is out, until it's dismissed.
struct UpdateBanner: View {
    @Environment(CoffeeModel.self) private var model
    let version: AppVersion
    let onShowNotes: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let homebrew = model.homebrew
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                BadgeView(badge: .update, size: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Kufi \(version.description) is available")
                        .font(.subheadline.weight(.semibold))
                    Button(action: onShowNotes) {
                        HStack(spacing: 2) {
                            Text("See what's new")
                            Image(systemName: "chevron.right")
                                .imageScale(.small)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(IconButtonStyle())
                .help("Dismiss until the next version")
            }
            Group {
                if homebrew.state == .updating {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("Updating, Kufi reopens when it's done…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack(spacing: 6) {
                        if homebrew.canUpdate {
                            Button("Update") { homebrew.update() }
                                .buttonStyle(CoffeeCapsuleButtonStyle())
                                .help("Runs \(Homebrew.upgradeCommand); Kufi reopens when it's done")
                        }
                        CopyButton(title: "Copy Command", text: Homebrew.upgradeCommand)
                            .buttonStyle(CapsuleButtonStyle())
                            .help("Copies \(Homebrew.upgradeCommand) to run in Terminal")
                    }
                    .fixedSize()
                }
                if case .failed(let message) = homebrew.state {
                    UpdateFailure(message: message) { homebrew.showLog() }
                }
            }
            .padding(.leading, 36)
        }
        .padding(10)
        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 12, style: .continuous))
    }
}

/// Copies `text` and says "Copied" for a moment.
struct CopyButton: View {
    let title: String
    let text: String
    @State private var copied = false

    var body: some View {
        Button(copied ? "Copied" : title) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        }
    }
}
