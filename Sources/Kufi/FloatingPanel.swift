import AppKit
import KufiCore
import QuartzCore
import SwiftUI

/// A borderless panel that floats above everything (including full-screen apps and
/// all Spaces) without stealing keyboard focus from whatever you're typing in.
///
/// It appears with a scale-and-fade from its center and disappears with the reverse.
/// The animation runs on the content layer (not in SwiftUI), so it can't get mixed up
/// with the window being sized and positioned.
///
/// The chooser is the exception: it takes the keyboard (see `present(onKeyDown:onResignKey:)`),
/// though still without activating Kufi.
final class FloatingPanel: NSPanel {
    enum Placement {
        /// Requests and answers, where the user wants them.
        case card(PopupPosition)
        /// Short notices.
        case lowerThird
    }

    /// Between a card and the edge of the screen.
    private static let edgeGap: CGFloat = 16

    private static let hiddenScale: CGFloat = 0.85

    private let placement: Placement
    private let screenChoice: PopupScreen
    private let container = NSView()
    private var isDismissing = false
    private var onKeyDown: ((NSEvent) -> Void)?
    private var onResignKey: (() -> Void)?

    var isCard: Bool {
        if case .card = placement { true } else { false }
    }

    init<Content: View>(placement: Placement, on screen: PopupScreen, @ViewBuilder content: () -> Content) {
        self.placement = placement
        screenChoice = screen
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

    /// Like `present()`, but takes the keyboard until it's dismissed.
    /// - Parameter onResignKey: called when something else takes the keyboard, e.g. after a
    ///   click in another window.
    func present(onKeyDown: @escaping (NSEvent) -> Void, onResignKey: @escaping () -> Void) {
        self.onKeyDown = onKeyDown
        present()
        makeKey()
        self.onResignKey = onResignKey
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let onKeyDown {
            onKeyDown(event)
        } else {
            super.sendEvent(event)
        }
    }

    /// Comes before the main menu, where ⌘Q would quit Kufi although another app looks active.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, let onKeyDown else { return super.performKeyEquivalent(with: event) }
        onKeyDown(event)
        return true
    }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    func present() {
        let screens = NSScreen.screens
        if let index = screenChoice.index(in: screens.map(\.frame), pointer: NSEvent.mouseLocation) {
            setFrameOrigin(origin(in: screens[index].visibleFrame))
        }

        container.layoutSubtreeIfNeeded()
        alphaValue = 0
        orderFrontRegardless()

        if !Self.reduceMotion {
            let spring = CASpringAnimation(perceptualDuration: 0.45, bounce: 0.3)
            animateScale(from: Self.hiddenScale, to: 1, with: spring)
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }
    }

    private func origin(in visible: NSRect) -> NSPoint {
        let centerX = visible.midX - frame.width / 2
        // The window is larger than the card it shows, to make room for the shadow.
        let inset = Self.edgeGap - PopupMetrics.shadowMargin
        let topY = visible.maxY - frame.height - inset
        let origin = switch placement {
        case .card(.center): NSPoint(x: centerX, y: visible.midY - frame.height / 2)
        case .card(.top): NSPoint(x: centerX, y: topY)
        case .card(.topRight): NSPoint(x: visible.maxX - frame.width - inset, y: topY)
        case .lowerThird: NSPoint(x: centerX, y: visible.minY + visible.height * 0.22)
        }
        return NSPoint(x: origin.x.rounded(), y: origin.y.rounded())
    }

    /// System Settings → Accessibility → Motion.
    private static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func dismiss() {
        guard !isDismissing, isVisible else { return }
        isDismissing = true
        onResignKey = nil
        // The other app only gets the keyboard back once the panel is gone, so be quick, and
        // ignore key presses until then.
        let duration = onKeyDown == nil ? 0.2 : 0.1
        if onKeyDown != nil { onKeyDown = { _ in } }

        if !Self.reduceMotion {
            let shrink = CABasicAnimation()
            shrink.duration = duration
            shrink.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animateScale(from: 1, to: Self.hiddenScale, with: shrink)
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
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
    func shake(_ style: ShakeStyle) {
        guard !isDismissing, let motion = style.motion else { return }
        if Self.reduceMotion {
            pulse()
            return
        }
        let origin = frame.origin
        let path = CGMutablePath()
        path.move(to: origin)
        for swing in 0..<motion.swings {
            let y = origin.y + (swing.isMultiple(of: 2) ? motion.bounce : -motion.bounce)
            path.addLine(to: CGPoint(x: origin.x - motion.distance, y: y))
            path.addLine(to: CGPoint(x: origin.x + motion.distance, y: y))
        }
        path.addLine(to: origin)

        let animation = CAKeyframeAnimation()
        animation.path = path
        animation.duration = motion.duration
        animations = ["frameOrigin": animation]
        animator().setFrameOrigin(origin)
    }

    /// Instead of the shake with Reduce Motion: fades a little and comes back.
    private func pulse() {
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [1, 0.45, 1]
        animation.duration = 0.8
        container.layer?.add(animation, forKey: "pulse")
    }
}

/// Buttons react to the first click even though the panel isn't key yet.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
