import AppKit
import SwiftUI

@main
struct KufiApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        #if DEBUG
        DebugSnapshots.runIfRequested()
        #endif
    }

    var body: some Scene {
        let model = appDelegate.model

        MenuBarExtra {
            MenuBarPanel()
                .environment(model)
        } label: {
            MenuBarIcon(model: model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(initialTab: model.settings.createdChannelOnLaunch ? .pairing : .general)
                .environment(model)
        }
        .restorationBehavior(.disabled)
        // Open the settings on first launch so you can share your invite link.
        .defaultLaunchBehavior(model.settings.createdChannelOnLaunch ? .presented : .suppressed)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = CoffeeModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
    }

    /// `open kufi://coffee` asks for coffee (handy for Raycast/Alfred/Shortcuts hotkeys).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == Bundle.main.kufiURLScheme && url.host() == "coffee" {
            model.askForCoffee(confirm: true)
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
}
