import AppKit
import QuartzCore
import SwiftUI

/// A borderless panel that floats above everything (including full-screen apps and
/// all Spaces) without stealing keyboard focus from whatever you're typing in.
///
/// It appears with a scale-and-fade from its center and disappears with the reverse.
/// The animation runs on the content layer (not in SwiftUI), so it can't get mixed up
/// with the window being sized and positioned.
final class FloatingPanel: NSPanel {
    enum Placement {
        case center
        case lowerThird
    }

    private static let hiddenScale: CGFloat = 0.85

    private let placement: Placement
    private let container = NSView()
    private var isDismissing = false

    init<Content: View>(placement: Placement = .center, @ViewBuilder content: () -> Content) {
        self.placement = placement
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        backgroundColor = .clear
        isOpaque = false
        // The SwiftUI card draws its own soft shadow inside a transparent margin.
        hasShadow = false
        animationBehavior = .none

        let host = FirstClickHostingView(rootView: content())
        let size = host.fittingSize
        container.frame = NSRect(origin: .zero, size: size)
        container.wantsLayer = true
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        contentView = container
        setContentSize(size)
    }

    // Allows clicking the buttons; the panel still doesn't activate the app.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func present() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        if let visible = screen?.visibleFrame {
            let x = visible.midX - frame.width / 2
            let y = switch placement {
            case .center: visible.midY - frame.height / 2
            case .lowerThird: visible.minY + visible.height * 0.22
            }
            setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
        }

        container.layoutSubtreeIfNeeded()
        alphaValue = 0
        orderFrontRegardless()

        let spring = CASpringAnimation(perceptualDuration: 0.45, bounce: 0.3)
        animateScale(from: Self.hiddenScale, to: 1, with: spring)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }
    }

    func dismiss() {
        guard !isDismissing, isVisible else { return }
        isDismissing = true

        let shrink = CABasicAnimation()
        shrink.duration = 0.2
        shrink.timingFunction = CAMediaTimingFunction(name: .easeIn)
        animateScale(from: 1, to: Self.hiddenScale, with: shrink)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.orderOut(nil) }
        }
    }

    /// Scales the content around its center.
    private func animateScale(from: CGFloat, to: CGFloat, with animation: CABasicAnimation) {
        guard let layer = container.layer else { return }
        animation.keyPath = "transform"
        animation.fromValue = NSValue(caTransform3D: centeredScale(from))
        animation.toValue = NSValue(caTransform3D: centeredScale(to))
        if let spring = animation as? CASpringAnimation {
            spring.duration = spring.settlingDuration
        }
        // Keep the final state (matters for dismiss: stay small until ordered out).
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: "scale")
    }

    /// AppKit anchors view layers at the bottom-left corner, so scale around the
    /// center by translating there and back.
    private func centeredScale(_ scale: CGFloat) -> CATransform3D {
        let size = container.bounds.size
        var transform = CATransform3DMakeTranslation(size.width / 2, size.height / 2, 0)
        transform = CATransform3DScale(transform, scale, scale, 1)
        return CATransform3DTranslate(transform, -size.width / 2, -size.height / 2, 0)
    }

    /// The classic "wrong password" wiggle, to catch the eye.
    func shake() {
        guard !isDismissing else { return }
        let origin = frame.origin
        let path = CGMutablePath()
        path.move(to: origin)
        for _ in 0..<4 {
            path.addLine(to: CGPoint(x: origin.x - 14, y: origin.y))
            path.addLine(to: CGPoint(x: origin.x + 14, y: origin.y))
        }
        path.addLine(to: origin)

        let animation = CAKeyframeAnimation()
        animation.path = path
        animation.duration = 0.5
        animations = ["frameOrigin": animation]
        animator().setFrameOrigin(origin)
    }
}

/// Buttons react to the first click even though the panel isn't key yet.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
