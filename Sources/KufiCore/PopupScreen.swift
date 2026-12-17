import CoreGraphics

/// Which screen popups appear on, if there are several.
public enum PopupScreen: String, CaseIterable, Sendable {
    /// The one you're most likely looking at.
    case pointer
    /// The one set as the main display in the system settings.
    case main

    /// - Parameter frames: the screens in AppKit's order and coordinates: the main display
    ///   comes first, and y points up.
    /// - Returns: the index of the screen to use, or `nil` without any screen.
    public func index(in frames: [CGRect], pointer: CGPoint) -> Int? {
        guard !frames.isEmpty else { return nil }
        switch self {
        case .main:
            return 0
        case .pointer:
            // At the top edge of a screen the pointer is at `maxY`, which `CGRect.contains`
            // would count as the screen above.
            return frames.firstIndex {
                $0.minX <= pointer.x && pointer.x < $0.maxX && $0.minY < pointer.y && pointer.y <= $0.maxY
            } ?? 0
        }
    }
}
