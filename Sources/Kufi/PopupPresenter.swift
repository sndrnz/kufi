import AppKit
import KufiCore
import SwiftUI

/// Shows the floating popups: the coffee request, answers, and short toasts.
@MainActor
final class PopupPresenter {
    private let settings: AppSettings
    private var requestPanel: FloatingPanel?
    private var transientPanels: [FloatingPanel] = []
    /// Shows nothing and plays no sound (debug self-test).
    var isMuted = false

    init(settings: AppSettings) {
        self.settings = settings
    }

    func showRequest(
        from buddyID: Buddy.ID?, senderName: String, sentAt: Date, expiresAt: Date,
        onAnswer: @escaping (CoffeeAnswer) -> Void
    ) {
        closeRequest()
        guard !isMuted else { return }
        let panel = FloatingPanel(placement: .card(settings.popupPosition), on: settings.popupScreen) {
            RequestPopup(senderName: senderName, sentAt: sentAt, expiresAt: expiresAt, onAnswer: onAnswer)
                .popupTheme(for: buddyID, from: settings)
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

    /// A card in the same place as requests, e.g. your buddy's answer. Click to dismiss.
    func showMessage(about buddyID: Buddy.ID?, badge: Badge, title: String, subtitle: String?,
                     sound: PopupSound = .none, duration: TimeInterval = 8) {
        guard !isMuted else { return }
        var panelRef: FloatingPanel?
        let panel = FloatingPanel(placement: .card(settings.popupPosition), on: settings.popupScreen) {
            MessagePopup(badge: badge, title: title, subtitle: subtitle)
                .popupTheme(for: buddyID, from: settings)
                .onTapGesture { [weak self] in
                    if let panelRef { self?.dismiss(panelRef) }
                }
        }
        panelRef = panel
        show(panel, for: duration)
        if settings.playAnswerSounds { sound.play() }
    }

    /// A small notice in the lower third of the screen.
    func showToast(about buddyID: Buddy.ID? = nil, badge: Badge, title: String, subtitle: String? = nil,
                   duration: TimeInterval = 3.5) {
        guard !isMuted else { return }
        var panelRef: FloatingPanel?
        let panel = FloatingPanel(placement: .lowerThird, on: settings.popupScreen) {
            ToastView(badge: badge, title: title, subtitle: subtitle)
                .popupTheme(for: buddyID, from: settings)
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
