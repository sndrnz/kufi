import KufiCore
import SwiftUI

/// Settings → What's New: the notes for this version and the two before it, from CHANGELOG.md.
struct WhatsNewSettingsPane: View {
    @Environment(CoffeeModel.self) private var model

    static let releasesURL = URL(string: "https://github.com/sndrnz/kufi/releases")!

    var body: some View {
        SettingsPane {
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
