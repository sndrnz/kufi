#if DEBUG
import AppKit
import KufiCore
import SwiftUI

/// Renders the main views to PNGs (light and dark) and exits, for checking layouts
/// without clicking through the app:
///
///     KUFI_SNAPSHOT_DIR=/tmp/kufi-shots swift run Kufi
///
/// Glass and materials can't be rendered offscreen, so cards are drawn solid.
@MainActor
enum DebugSnapshots {
    static func runIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["KUFI_SNAPSHOT_DIR"] else { return }
        let directory = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        _ = NSApplication.shared  // views use NSApp, which doesn't exist yet during App.init

        // Separate, throwaway defaults per model; nothing here connects or publishes.
        func model(_ suite: String, buddies: [Buddy], version: String? = nil) -> CoffeeModel {
            let name = "kufi-snapshots-\(suite)"
            let defaults = UserDefaults(suiteName: name)!
            defaults.removePersistentDomain(forName: name)
            defaults.set("Jamie", forKey: "name")
            defaults.set("snapshot", forKey: "clientID")
            let settings = AppSettings(defaults: defaults)
            buddies.forEach(settings.addBuddy)
            return CoffeeModel(settings: settings, version: version.flatMap(AppVersion.init))
        }
        let alex = Buddy(channel: .generate(), name: "Alex", peerID: "a", origin: .youAdded,
                         addedAt: .now.addingTimeInterval(-30 * 86400), lastCoffeeAt: .now.addingTimeInterval(-7200))
        let sam = Buddy(channel: .generate(), name: "Sam Rivera", peerID: "s", origin: .youAdded,
                        addedAt: .now.addingTimeInterval(-3 * 86400))
        let maya = Buddy(channel: .generate(), name: "Maya", peerID: "m", origin: .theyAdded)

        let empty = model("empty", buddies: [])
        let single = model("single", buddies: [alex])
        let busy = model("busy", buddies: [alex, sam, maya])
        busy.populateForSnapshots(waitingFor: sam.id, meetupWith: maya.id, historyWith: alex)
        let counting = model("counting", buddies: [alex])
        counting.debugSetState(pending: [], meetups: [
            Meetup(requestID: "debug", buddyID: alex.id, youAsked: true, answeredAt: .now.addingTimeInterval(-80)),
        ], history: [])
        // Updated from a version before What's New, so the panel points to the notes.
        let updated = model("updated", buddies: [alex, sam], version: "0.1.1")
        // A newer version is out too: its hint replaces the What's New one.
        let outdated = model("outdated", buddies: [alex, sam], version: "0.1.1")
        outdated.updates.debugSetLatest(LatestRelease(
            version: AppVersion("0.3.0")!, url: UpdateCheck.releasesPage,
            notes: ["**Update hints.** Kufi tells you when a new version is out.",
                    "Turn it off under **About → Updates**."]))
        outdated.homebrew.debugPretend(brew: "/opt/homebrew/bin/brew", state: .idle)
        // The same, after Homebrew couldn't download it.
        let failed = model("failed", buddies: [alex], version: "0.1.1")
        failed.updates.debugSetLatest(outdated.updates.latest!)
        failed.homebrew.debugPretend(brew: "/opt/homebrew/bin/brew", state: .failed("Couldn't download the update"))

        // Manual checks: nothing newer, still running, and without a network.
        let latest = model("latest", buddies: [alex], version: "0.3.0")
        latest.updates.debugSetLatest(outdated.updates.latest!)
        let checking = model("checking", buddies: [alex], version: "0.1.1")
        checking.updates.debugSetManualCheck(.checking)
        let offline = model("offline", buddies: [alex], version: "0.1.1")
        offline.updates.debugSetManualCheck(.failed)

        // Everything under Appearance changed, on the Mac that counts down to a coffee.
        let customized = model("customized", buddies: [alex, sam, maya])
        customized.populateForSnapshots(waitingFor: sam.id, meetupWith: maya.id, historyWith: alex)
        customized.settings.accentTheme = .blueberry
        customized.settings.updateBuddy(alex.id) { $0.theme = .raspberry }
        customized.settings.updateBuddy(sam.id) { $0.theme = .matcha }
        customized.settings.menuBarSymbol = .mug
        customized.settings.countdownSymbol = .stopwatch
        customized.settings.countdownFormat = .seconds
        customized.settings.popupPosition = .topRight
        customized.settings.popupScreen = .main
        customized.settings.shakeStyle = .off
        customized.settings.requestSound = .none
        let accentPopups = model("accent-popups", buddies: [alex])
        accentPopups.settings.accentTheme = .blueberry
        accentPopups.settings.updateBuddy(alex.id) { $0.theme = .raspberry }
        accentPopups.settings.buddyColorPopups = false
        let customizedCounting = model("customized-counting", buddies: [alex])
        customizedCounting.settings.countdownSymbol = .stopwatch
        customizedCounting.settings.countdownFormat = .seconds
        customizedCounting.debugSetState(pending: [], meetups: Array(counting.meetups.values), history: [])

        // Quiet until the day after tomorrow, whenever this runs.
        let calendar = Calendar.current
        let minutesNow = calendar.component(.hour, from: .now) * 60 + calendar.component(.minute, from: .now)
        let nextAvailable = calendar.component(.weekday, from: calendar.date(byAdding: .day, value: 2, to: .now)!)
        let quiet = model("quiet", buddies: [alex])
        quiet.settings.quietHours.availableDays = [nextAvailable]
        quiet.settings.quietHoursEnabled = true
        // Snoozed for longer than the hour until quiet hours start.
        let quietSoon = model("quiet-soon", buddies: [alex])
        quietSoon.settings.quietHours = QuietHours(availableFrom: (minutesNow + 23 * 60) % (24 * 60),
                                                   availableTo: (minutesNow + 60) % (24 * 60),
                                                   availableDays: Set(1...7))
        quietSoon.settings.quietHoursEnabled = true
        quietSoon.snooze(for: 2 * 3600)
        // The settings with quiet hours, as they come and for a night shift.
        let workday = model("workday", buddies: [alex])
        workday.settings.quietHoursEnabled = true
        customized.settings.quietHours = QuietHours(availableFrom: 22 * 60, availableTo: 6 * 60, availableDays: [1, 6, 7])
        customized.settings.quietHoursEnabled = true

        let answer = CoffeeAnswer.onMyWay
        let views: [(String, AnyView)] = [
            ("request", AnyView(RequestPopup(senderName: "Alex", sentAt: .now.addingTimeInterval(-150),
                                             expiresAt: .now.addingTimeInterval(450)) { _ in })),
            ("answer", AnyView(MessagePopup(badge: answer.badge, title: answer.title(name: "Alex"),
                                            subtitle: answer.subtitle))),
            ("meetup", AnyView(MessagePopup(badge: .coffee, title: "Time for coffee with Alex",
                                            subtitle: "Alex should be on the way."))),
            ("toast", AnyView(ToastView(badge: .sent, title: "Coffee request sent",
                                        subtitle: "Waiting for an answer…"))),
            ("menubar-countdown", AnyView(MenuBarIcon(model: counting))),
            ("menubar-countdown-customized", AnyView(MenuBarIcon(model: customizedCounting))),
            ("menubar-icons", AnyView(HStack(spacing: 12) {
                ForEach(MenuBarSymbol.allCases, id: \.self) { option in
                    Image(systemName: option.symbol(connected: true))
                    Image(systemName: option.symbol(connected: false))
                }
            })),
            ("request-accents", AnyView(LazyVGrid(columns: [GridItem(.fixed(480)), GridItem(.fixed(480))]) {
                ForEach(AccentTheme.allCases, id: \.self) { theme in
                    RequestPopup(senderName: "Alex", sentAt: .now.addingTimeInterval(-150),
                                 expiresAt: .now.addingTimeInterval(450)) { _ in }
                        .environment(\.accentTheme, theme)
                }
            })),
            // In Alex's color, and in the accent color with the setting turned off.
            ("request-buddy-color", AnyView(VStack {
                ForEach([true, false], id: \.self) { inBuddyColor in
                    RequestPopup(senderName: "Alex", sentAt: .now.addingTimeInterval(-150),
                                 expiresAt: .now.addingTimeInterval(450)) { _ in }
                        .popupTheme(for: alex.id, from: (inBuddyColor ? customized : accentPopups).settings)
                }
            })),
            ("panel-customized", AnyView(panel(customized))),
            ("panel-empty", AnyView(panel(empty))),
            ("panel-single", AnyView(panel(single))),
            ("panel-busy", AnyView(panel(busy))),
            ("panel-quiet-hours", AnyView(panel(quiet))),
            ("panel-snoozed-then-quiet", AnyView(panel(quietSoon))),
            ("panel-updated", AnyView(panel(updated))),
            ("panel-outdated", AnyView(panel(outdated))),
            ("panel-update-failed", AnyView(panel(failed))),
        ]

        for scheme in [ColorScheme.light, .dark] {
            for (name, view) in views {
                let content = view
                    .environment(\.opaqueCards, true)
                    .padding(24)
                    .background(LinearGradient(colors: [Color(red: 0.35, green: 0.45, blue: 0.75),
                                                        Color(red: 0.65, green: 0.35, blue: 0.6)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing))
                    .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: content)
                renderer.scale = 2
                guard let image = renderer.cgImage,
                      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                else { continue }
                let file = directory.appending(path: "\(name)-\(scheme == .dark ? "dark" : "light").png")
                try? png.write(to: file)
                print(file.path)
            }
        }
        // Settings tabs (the window's toolbar can't be rendered offscreen, only the content).
        let panes: [(String, AnyView)] = [
            ("general", AnyView(GeneralSettingsPane().environment(single))),
            ("general-quiet-hours", AnyView(GeneralSettingsPane().environment(workday))),
            ("general-customized", AnyView(GeneralSettingsPane().environment(customized)
                .accentTheme(from: customized.settings))),
            ("appearance", AnyView(AppearanceSettingsPane().environment(single))),
            ("appearance-customized", AnyView(AppearanceSettingsPane().environment(customized)
                .accentTheme(from: customized.settings))),
            ("buddies-empty", AnyView(BuddiesSettingsPane().environment(empty))),
            ("buddies", AnyView(BuddiesSettingsPane().environment(busy))),
            ("buddies-customized", AnyView(BuddiesSettingsPane().environment(customized)
                .accentTheme(from: customized.settings))),
            ("buddy-options", AnyView(BuddyOptionsView(theme: .constant(.raspberry)))),
            ("buddy-options-default", AnyView(BuddyOptionsView(theme: .constant(nil)))),
            ("history", AnyView(BuddyHistoryView(buddy: alex).environment(busy))),
            ("history-empty", AnyView(BuddyHistoryView(buddy: maya).environment(busy))),
            // A development build, so "Unreleased" shows too.
            ("whats-new", AnyView(WhatsNewSettingsPane().environment(single))),
            ("whats-new-update", AnyView(WhatsNewSettingsPane().environment(outdated))),
            ("about", AnyView(AboutSettingsPane().environment(single))),
            ("about-latest", AnyView(AboutSettingsPane().environment(latest))),
            ("about-update", AnyView(AboutSettingsPane().environment(outdated))),
            ("about-checking", AnyView(AboutSettingsPane().environment(checking))),
            ("about-check-failed", AnyView(AboutSettingsPane().environment(offline))),
            ("whats-new-update-failed", AnyView(WhatsNewSettingsPane().environment(failed))),
        ]
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            for (pane, view) in panes {
                let file = directory.appending(path: "settings-\(pane)-\(name).png")
                renderWindow(view, appearance: appearance, to: file)
            }
        }
        exit(0)
    }

    /// Renders through a real (offscreen) window so native controls such as text fields,
    /// buttons and switches are drawn too, which `ImageRenderer` can't do.
    private static func renderWindow(_ view: some View, appearance: NSAppearance.Name, to file: URL) {
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.orderFrontRegardless()
        RunLoop.current.run(until: .now.addingTimeInterval(0.5))
        window.makeFirstResponder(nil)
        RunLoop.current.run(until: .now.addingTimeInterval(0.2))

        // Render the window's layer tree (cacheDisplay skips most SwiftUI content).
        guard let layer = window.contentView?.superview?.layer ?? host.layer else { return }
        let scale: CGFloat = 2
        let pixelSize = CGSize(width: size.width * scale, height: size.height * scale)
        guard let context = CGContext(data: nil, width: Int(pixelSize.width), height: Int(pixelSize.height),
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }
        NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
            context.setFillColor(NSColor.windowBackgroundColor.cgColor)
        }
        context.fill(CGRect(origin: .zero, size: pixelSize))
        context.scaleBy(x: scale, y: scale)
        layer.render(in: context)
        guard let image = context.makeImage() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: file)
        window.orderOut(nil)
        print(file.path)
    }

    private static func panel(_ model: CoffeeModel) -> some View {
        MenuBarPanel()
            .environment(model)
            .accentTheme(from: model.settings)
            .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 12))
    }
}

extension CoffeeModel {
    /// Fake state for the snapshots: waiting for an answer, snoozed, some history.
    func populateForSnapshots(waitingFor buddyID: Buddy.ID, meetupWith: Buddy.ID? = nil, historyWith buddy: Buddy) {
        func event(_ kind: CoffeeEvent.Kind, hoursAgo: Double) -> CoffeeEvent {
            CoffeeEvent(kind: kind, buddyID: buddy.id, buddyName: buddy.displayName,
                        date: .now.addingTimeInterval(-hoursAgo * 3600))
        }
        debugSetState(
            pending: [PendingRequest(id: "debug", buddyID: buddyID, sentAt: .now.addingTimeInterval(-200))],
            meetups: meetupWith.map {
                [Meetup(requestID: "debug-meetup", buddyID: $0, youAsked: true, answeredAt: .now.addingTimeInterval(-80))]
            } ?? [],
            history: [
                event(.theyAnswered(.onMyWay), hoursAgo: 1),
                event(.theyCalledOff, hoursAgo: 1.5),
                event(.youAsked, hoursAgo: 1.05),
                event(.youAnswered(.missed), hoursAgo: 2),
                event(.youAnswered(.cantRightNow), hoursAgo: 2.5),
                event(.youAnswered(.fiveMinutes), hoursAgo: 26),
                event(.noAnswer, hoursAgo: 28),
                event(.youAsked, hoursAgo: 28.2),
                event(.youCancelled, hoursAgo: 50),
                event(.youAsked, hoursAgo: 50.05),
                event(.youAnswered(.snoozed), hoursAgo: 75),
                event(.theyCancelled, hoursAgo: 76),
                event(.theyAnswered(.onMyWay), hoursAgo: 24 * 9),
                event(.theyAdded, hoursAgo: 24 * 30),
            ]
        )
        settings.snoozedUntil = .now.addingTimeInterval(3600)
    }
}
#endif
