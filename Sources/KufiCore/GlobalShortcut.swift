import Foundation

/// A keyboard shortcut that works in every app. It belongs to a physical key, so it stays in
/// the same place when the keyboard layout changes.
public struct GlobalShortcut: Codable, Equatable, Sendable {
    public struct Modifiers: OptionSet, Codable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)

        /// In the order macOS shows them, e.g. "⌃⌥⌘".
        public var symbols: String {
            let all: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            return all.filter { contains($0.0) }.map(\.1).joined()
        }
    }

    /// Why a shortcut would get in the way of other apps.
    public enum Problem: Equatable, Sendable {
        /// Typing, or something most apps use themselves, such as ⌘C or ⌃C.
        case needsMoreModifiers
        /// ⌥ and ⇧⌥ type characters, such as @ on a Swiss keyboard.
        case typesCharacters
    }

    /// The virtual key code (`kVK_…`).
    public var keyCode: Int
    public var modifiers: Modifiers

    public init(keyCode: Int, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public var problem: Problem? {
        if Self.functionKeys[keyCode] != nil { return nil }
        let main = modifiers.subtracting(.shift)
        if main.isEmpty { return .needsMoreModifiers }
        // Launchers commonly use ⌥Space and the like.
        if keyCode == Self.space { return nil }
        if main == .option { return Self.namedKeys[keyCode] == nil ? .typesCharacters : .needsMoreModifiers }
        // One modifier isn't enough: ⌘C copies and ⌃C stops a command in Terminal.
        return modifiers == .control || modifiers == .command ? .needsMoreModifiers : nil
    }

    /// The name of a key that doesn't type a visible character; the others depend on the
    /// keyboard layout.
    public static func name(ofKey keyCode: Int) -> String? {
        functionKeys[keyCode] ?? namedKeys[keyCode]
    }

    private static let space = 49

    private static let functionKeys: [Int: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9",
        109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17",
        79: "F18", 80: "F19", 90: "F20",
    ]

    private static let namedKeys: [Int: String] = [
        space: "Space", 36: "↩", 48: "⇥", 51: "⌫", 53: "⎋", 71: "⌧", 76: "⌤", 115: "↖", 116: "⇞",
        117: "⌦", 119: "↘", 121: "⇟", 123: "←", 124: "→", 125: "↓", 126: "↑",
    ]

    public func encoded() -> Data {
        // Encoding plain values cannot fail.
        try! JSONEncoder().encode(self)
    }

    public static func decode(_ data: Data) -> GlobalShortcut? {
        try? JSONDecoder().decode(GlobalShortcut.self, from: data)
    }
}
