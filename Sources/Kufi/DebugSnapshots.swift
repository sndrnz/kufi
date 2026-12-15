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
        func model(_ suite: String, contacts: [Contact]) -> CoffeeModel {
            let name = "kufi-snapshots-\(suite)"
            let defaults = UserDefaults(suiteName: name)!
            defaults.removePersistentDomain(forName: name)
            defaults.set("Jamie", forKey: "name")
            defaults.set("snapshot", forKey: "clientID")
            let settings = AppSettings(defaults: defaults)
            contacts.forEach(settings.addContact)
            return CoffeeModel(settings: settings)
        }
        let alex = Contact(channel: .generate(), name: "Alex", peerID: "a", status: .connected,
                           addedAt: .now.addingTimeInterval(-30 * 86400), lastCoffeeAt: .now.addingTimeInterval(-7200))
        let sam = Contact(channel: .generate(), name: "Sam Rivera", peerID: "s", status: .connected,
                          addedAt: .now.addingTimeInterval(-3 * 86400))
        let invite = Contact(channel: .generate())
        let gone = Contact(channel: .generate(), name: "Kim", peerID: "k", status: .removedByPeer)

        let empty = model("empty", contacts: [])
        let single = model("single", contacts: [alex])
        let busy = model("busy", contacts: [alex, sam, invite, gone])
        busy.populateForSnapshots(waitingFor: sam.id)

        let answer = CoffeeAnswer.onMyWay
        let views: [(String, AnyView)] = [
            ("request", AnyView(RequestPopup(senderName: "Alex", sentAt: .now.addingTimeInterval(-150),
                                             expiresAt: .now.addingTimeInterval(450)) { _ in })),
            ("answer", AnyView(MessagePopup(badge: answer.badge, title: answer.title(name: "Alex"),
                                            subtitle: answer.subtitle))),
            ("toast", AnyView(ToastView(badge: .sent, title: "Coffee request sent",
                                        subtitle: "Waiting for an answer…"))),
            ("panel-empty", AnyView(panel(empty))),
            ("panel-single", AnyView(panel(single))),
            ("panel-busy", AnyView(panel(busy))),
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
            ("contacts-empty", AnyView(ContactsSettingsPane().environment(empty))),
            ("contacts", AnyView(ContactsSettingsPane().environment(busy))),
            ("about", AnyView(AboutSettingsPane().environment(single))),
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
            .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 12))
    }
}

extension CoffeeModel {
    /// Fake state for the snapshots: waiting for an answer, snoozed, some history.
    func populateForSnapshots(waitingFor contactID: Contact.ID) {
        debugSetState(
            pending: [PendingRequest(id: "debug", contactID: contactID, sentAt: .now.addingTimeInterval(-200))],
            activity: [
                Activity(badge: CoffeeAnswer.onMyWay.badge, text: "Alex is on the way!",
                         date: .now.addingTimeInterval(-3600)),
                Activity(badge: .missed, text: "You missed a coffee from Alex",
                         date: .now.addingTimeInterval(-7200)),
                Activity(badge: CoffeeAnswer.cantRightNow.badge, text: "You told Alex: Not now",
                         date: .now.addingTimeInterval(-9000)),
            ]
        )
        settings.snoozedUntil = .now.addingTimeInterval(3600)
    }
}
#endif
