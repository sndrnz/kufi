import AppKit
import KufiCore
import SwiftUI

/// How Kufi is installed and updated (see README).
let upgradeCommand = "brew upgrade kufi"

/// Settings → What's New: the notes for this version and the two before it, from CHANGELOG.md,
/// and a newer version's notes from its GitHub release once one is out.
struct WhatsNewSettingsPane: View {
    @Environment(CoffeeModel.self) private var model

    static let releasesURL = URL(string: "https://github.com/sndrnz/kufi/releases")!

    var body: some View {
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
            SettingsRow("Update with Homebrew", subtitle: upgradeCommand) {
                CopyButton(title: "Copy Command", text: upgradeCommand)
            }
        }
    }
}

private struct ReleaseNoteItem: View {
    let markdown: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
                .foregroundStyle(.secondary)
            Text(attributed)
                .tint(.coffee)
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
    let version: AppVersion
    let onShowNotes: () -> Void
    let onDismiss: () -> Void

    var body: some View {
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
            CopyButton(title: "Copy", text: upgradeCommand)
                .buttonStyle(CapsuleButtonStyle())
                .fixedSize()
                .help("Copy “\(upgradeCommand)” to run in Terminal")
            Button(action: onDismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(IconButtonStyle())
            .help("Dismiss until the next version")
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
