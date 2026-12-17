import Foundation

/// Who can be picked in the chooser, in the same order as everywhere else, so everyone keeps
/// their number.
public struct AskChoices: Equatable, Sendable {
    public struct Choice: Equatable, Sendable {
        public let id: Buddy.ID
        /// Not while you're already waiting for them or about to have coffee together.
        public let isAvailable: Bool

        public init(id: Buddy.ID, isAvailable: Bool) {
            self.id = id
            self.isAvailable = isAvailable
        }
    }

    public let choices: [Choice]

    public init(_ choices: [Choice]) {
        self.choices = choices
    }

    /// Who's selected at first: the one you asked last, else the first one you can ask.
    public func initialSelection(lastAsked: Buddy.ID?) -> Buddy.ID? {
        let available = choices.filter(\.isAvailable)
        return (available.first { $0.id == lastAsked } ?? available.first)?.id
    }

    /// The next one you can ask, going around at the ends.
    public func next(after id: Buddy.ID?) -> Buddy.ID? {
        Self.next(after: id, in: choices)
    }

    public func previous(before id: Buddy.ID?) -> Buddy.ID? {
        Self.next(after: id, in: choices.reversed())
    }

    private static func next(after id: Buddy.ID?, in choices: [Choice]) -> Buddy.ID? {
        let start = choices.firstIndex { $0.id == id }.map { $0 + 1 } ?? 0
        return (choices[start...] + choices[..<start]).first(where: \.isAvailable)?.id
    }

    /// The one to ask with a number key, starting at 1; `nil` if that's nobody you can ask.
    public func choice(numbered number: Int) -> Buddy.ID? {
        guard choices.indices.contains(number - 1), choices[number - 1].isAvailable else { return nil }
        return choices[number - 1].id
    }

    public func isAvailable(_ id: Buddy.ID) -> Bool {
        choices.contains { $0.id == id && $0.isAvailable }
    }
}
