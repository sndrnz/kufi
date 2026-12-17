import AppKit
import KufiCore
import SwiftUI

@main
struct KufiApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openSettings) private var openSettings

    init() {
        #if DEBUG
        DebugSnapshots.runIfRequested()
        DebugSelfTest.runIfRequested()
        #endif
    }

    var body: some Scene {
        let model = appDelegate.model

        MenuBarExtra {
            MenuBarPanel()
                .environment(model)
                .accentTheme(from: model.settings)
        } label: {
            MenuBarIcon(model: model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(model)
                .accentTheme(from: model.settings)
        }
        .restorationBehavior(.disabled)
        // Open the settings on first launch so you can add your first coffee buddy.
        .defaultLaunchBehavior(model.settings.isFirstLaunch ? .presented : .suppressed)
        .onChange(of: model.settingsRequests) {
            NSApp.activate()
            openSettings()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = CoffeeModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
    }

    /// Launching Kufi again while it's running (Finder, Spotlight, Raycast…) opens the
    /// settings, as a menu bar app has no other window to show. The first launch, including
    /// the one at login, doesn't come through here.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        model.requestSettings()
        return false
    }

    /// `open kufi://coffee?to=Name` asks someone for coffee (handy for Raycast/Alfred/Shortcuts
    /// hotkeys). Without `to`, it asks your only coffee buddy, or opens the chooser.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == Bundle.main.kufiURLScheme && url.host() == "coffee" {
            let name = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "to" }?.value
            model.askForCoffee(named: name)
        }
    }
}

extension Bundle {
    /// The URL scheme from Info.plist: `kufi`, or `kufi-dev` for builds made with
    /// `scripts/build-app.sh --dev`.
    var kufiURLScheme: String {
        let types = object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
        let schemes = types?.first?["CFBundleURLSchemes"] as? [String]
        return schemes?.first ?? "kufi"
    }

    /// The URL that asks for coffee, e.g. `kufi://coffee`.
    var coffeeURL: String { "\(kufiURLScheme)://coffee" }

    /// `0.2.0` in a release, `0.1.1-3-gabc1234` between tags, `dev` without a bundle.
    var shortVersion: String {
        object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}

extension ReleaseNotes {
    /// CHANGELOG.md, which `scripts/build-app.sh` copies into the app bundle. Debug builds
    /// run with `swift run` have no bundle, so they read it from the source tree.
    static let bundled: ReleaseNotes = {
        var url = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md")
        #if DEBUG
        if url == nil {
            url = URL(filePath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
                .appending(path: "CHANGELOG.md")
        }
        #endif
        guard let url, let markdown = try? String(contentsOf: url, encoding: .utf8) else {
            return ReleaseNotes(releases: [])
        }
        return parse(markdown)
    }()
}
