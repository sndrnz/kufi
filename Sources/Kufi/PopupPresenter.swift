import AppKit
import KufiCore
import SwiftUI

/// Shows the floating popups: the coffee request, answers, and short toasts.
@MainActor
final class PopupPresenter {
    private let settings: AppSettings
    private var requestPanel: FloatingPanel?
    private var transientPanels: [FloatingPanel] = []
    /// The ones in `transientPanels` that are in the same place as the chooser.
    private var messagePanels: [FloatingPanel] { transientPanels.filter(\.isCard) }
    private var chooserPanel: FloatingPanel?
    /// The app you were in before Kufi became active, if it did.
    private var previousApp: NSRunningApplication?
    /// Shows nothing and plays no sound (debug self-test).
    var isMuted = false

    init(settings: AppSettings) {
        self.settings = settings
        previousApp = NSWorkspace.shared.frontmostApplication
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let app, app != .current { self?.previousApp = app }
            }
        }
    }

    func showRequest(
        senderName: String, sentAt: Date, expiresAt: Date,
        onAnswer: @escaping (CoffeeAnswer) -> Void
    ) {
        closeRequest()
        // It would hide the request, or be hidden by it and still take key presses.
        closeChooser()
        guard !isMuted else { return }
        let panel = FloatingPanel(placement: .card(settings.popupPosition), on: settings.popupScreen) {
            RequestPopup(senderName: senderName, sentAt: sentAt, expiresAt: expiresAt, onAnswer: onAnswer)
                .accentTheme(from: settings)
        }
        requestPanel = panel
        panel.present()
        settings.requestSound.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak panel, settings] in
            panel?.shake(settings.shakeStyle)
        }
    }

    /// Re-play the sound and shake the open request popup.
    func nag() {
        guard let requestPanel else { return }
        if settings.repeatRequestSound { settings.requestSound.play() }
        requestPanel.shake(settings.shakeStyle)
    }

    func closeRequest() {
        requestPanel?.dismiss()
        requestPanel = nil
    }

    var isChooserOpen: Bool { chooserPanel != nil }

    /// Lets you pick who to ask. Unlike the other popups, it takes the keyboard (but doesn't
    /// activate Kufi, so the app you were in gets it back), and closes when it loses it.
    func showChooser(for model: CoffeeModel) {
        guard !isMuted, chooserPanel == nil else { return }
        messagePanels.forEach(dismiss)
        let chooser = AskChooser(model: model) { [weak self] in self?.closeChooser() }
        let panel = FloatingPanel(placement: .card(settings.popupPosition), on: settings.popupScreen) {
            AskChooserView(chooser: chooser)
                .environment(model)
                .accentTheme(from: settings)
        }
        chooserPanel = panel
        panel.present(onKeyDown: chooser.handle) { [weak self] in
            // You went somewhere else, so leave the focus there.
            self?.closeChooser(returningFocus: false)
        }
    }

    func closeChooser(returningFocus: Bool = true) {
        guard let panel = chooserPanel else { return }
        chooserPanel = nil
        panel.dismiss()
        // Opening a kufi:// link activates Kufi, unlike the shortcut. Without a window of its
        // own (the settings), key presses would go nowhere after this.
        if returningFocus, NSApp.isActive, !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }),
           let previousApp, !previousApp.isTerminated {
            NSApp.yieldActivation(to: previousApp)
            previousApp.activate()
        }
    }

    /// A card in the same place as requests, e.g. your buddy's answer. Click to dismiss.
    func showMessage(badge: Badge, title: String, subtitle: String?, sound: PopupSound = .none, duration: TimeInterval = 8) {
        guard !isMuted else { return }
        closeChooser()
        var panelRef: FloatingPanel?
        let panel = FloatingPanel(placement: .card(settings.popupPosition), on: settings.popupScreen) {
            MessagePopup(badge: badge, title: title, subtitle: subtitle)
                .accentTheme(from: settings)
                .onTapGesture { [weak self] in
                    if let panelRef { self?.dismiss(panelRef) }
                }
        }
        panelRef = panel
        show(panel, for: duration)
        if settings.playAnswerSounds { sound.play() }
    }

    /// A small notice in the lower third of the screen.
    func showToast(badge: Badge, title: String, subtitle: String? = nil, duration: TimeInterval = 3.5) {
        guard !isMuted else { return }
        var panelRef: FloatingPanel?
        let panel = FloatingPanel(placement: .lowerThird, on: settings.popupScreen) {
            ToastView(badge: badge, title: title, subtitle: subtitle)
                .accentTheme(from: settings)
                .onTapGesture { [weak self] in
                    if let panelRef { self?.dismiss(panelRef) }
                }
        }
        panelRef = panel
        show(panel, for: duration)
    }

    private func show(_ panel: FloatingPanel, for duration: TimeInterval) {
        transientPanels.append(panel)
        panel.present()
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self, weak panel] in
            if let panel { self?.dismiss(panel) }
        }
    }

    private func dismiss(_ panel: FloatingPanel) {
        guard let index = transientPanels.firstIndex(of: panel) else { return }
        transientPanels.remove(at: index)
        panel.dismiss()
    }
}
