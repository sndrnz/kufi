import AppKit
import KufiCore
import SwiftUI

/// Shows the floating popups: the coffee request, answers, and short toasts.
@MainActor
final class PopupPresenter {
    private var requestPanel: FloatingPanel?
    private var transientPanels: [FloatingPanel] = []
    /// Shows nothing and plays no sound (debug self-test).
    var isMuted = false

    func showRequest(
        senderName: String, sentAt: Date, expiresAt: Date,
        onAnswer: @escaping (CoffeeAnswer) -> Void
    ) {
        closeRequest()
        guard !isMuted else { return }
        let panel = FloatingPanel(placement: .center) {
            RequestPopup(senderName: senderName, sentAt: sentAt, expiresAt: expiresAt, onAnswer: onAnswer)
        }
        requestPanel = panel
        panel.present()
        NSSound(named: "Glass")?.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak panel] in panel?.shake() }
    }

    /// Re-play the sound and shake the open request popup.
    func nag() {
        guard let requestPanel else { return }
        NSSound(named: "Glass")?.play()
        requestPanel.shake()
    }

    func closeRequest() {
        requestPanel?.dismiss()
        requestPanel = nil
    }

    /// A centered card, e.g. your buddy's answer. Click to dismiss.
    func showMessage(badge: Badge, title: String, subtitle: String?, sound: String? = nil, duration: TimeInterval = 8) {
        guard !isMuted else { return }
        var panelRef: FloatingPanel?
        let panel = FloatingPanel(placement: .center) {
            MessagePopup(badge: badge, title: title, subtitle: subtitle)
                .onTapGesture { [weak self] in
                    if let panelRef { self?.dismiss(panelRef) }
                }
        }
        panelRef = panel
        show(panel, for: duration)
        if let sound { NSSound(named: sound)?.play() }
    }

    /// A small notice in the lower third of the screen.
    func showToast(badge: Badge, title: String, subtitle: String? = nil, duration: TimeInterval = 3.5) {
        guard !isMuted else { return }
        var panelRef: FloatingPanel?
        let panel = FloatingPanel(placement: .lowerThird) {
            ToastView(badge: badge, title: title, subtitle: subtitle)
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
