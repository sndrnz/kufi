import Foundation
import Testing
@testable import KufiCore

private let k = 40, c = 8, space = 49, left = 123, f5 = 96

@Suite struct GlobalShortcutTests {
    private static let fine: [GlobalShortcut] = [
        .init(keyCode: k, modifiers: [.control, .option]),
        .init(keyCode: k, modifiers: [.control, .command]),
        .init(keyCode: k, modifiers: [.shift, .command]),
        .init(keyCode: k, modifiers: [.control, .shift]),
        .init(keyCode: k, modifiers: [.control, .option, .shift, .command]),
        .init(keyCode: space, modifiers: .option),
        .init(keyCode: space, modifiers: .command),
        .init(keyCode: f5, modifiers: []),
        .init(keyCode: f5, modifiers: .shift),
    ]

    @Test(arguments: fine) func accepts(shortcut: GlobalShortcut) {
        #expect(shortcut.problem == nil)
    }

    private static let needingMore: [GlobalShortcut] = [
        .init(keyCode: k, modifiers: []),
        .init(keyCode: k, modifiers: .shift),
        .init(keyCode: c, modifiers: .command),
        .init(keyCode: c, modifiers: .control),
        .init(keyCode: left, modifiers: .command),
        .init(keyCode: left, modifiers: .option),
        .init(keyCode: space, modifiers: []),
        .init(keyCode: space, modifiers: .shift),
    ]

    @Test(arguments: needingMore) func refusesWhatAppsUse(shortcut: GlobalShortcut) {
        #expect(shortcut.problem == .needsMoreModifiers)
    }

    @Test func refusesWhatTypesCharacters() {
        #expect(GlobalShortcut(keyCode: k, modifiers: .option).problem == .typesCharacters)
        #expect(GlobalShortcut(keyCode: k, modifiers: [.option, .shift]).problem == .typesCharacters)
    }

    @Test func showsModifiersInTheUsualOrder() {
        #expect(GlobalShortcut.Modifiers([.command, .shift, .option, .control]).symbols == "⌃⌥⇧⌘")
    }

    @Test func survivesStoring() {
        let shortcut = GlobalShortcut(keyCode: k, modifiers: [.control, .option])
        #expect(GlobalShortcut.decode(shortcut.encoded()) == shortcut)
        #expect(GlobalShortcut.decode(Data("nonsense".utf8)) == nil)
    }
}

@Suite struct AskChoicesTests {
    private let alex = UUID(), sam = UUID(), maya = UUID()

    private func choices(busy: Set<UUID> = []) -> AskChoices {
        AskChoices([alex, sam, maya].map { .init(id: $0, isAvailable: !busy.contains($0)) })
    }

    @Test func startsWithTheLastOneAsked() {
        #expect(choices().initialSelection(lastAsked: sam) == sam)
        #expect(choices().initialSelection(lastAsked: nil) == alex)
        #expect(choices(busy: [alex, sam]).initialSelection(lastAsked: sam) == maya)
        #expect(choices(busy: [alex, sam, maya]).initialSelection(lastAsked: sam) == nil)
    }

    @Test func movesAroundAndSkipsBusyOnes() {
        #expect(choices().next(after: alex) == sam)
        #expect(choices().next(after: maya) == alex)
        #expect(choices().previous(before: alex) == maya)
        #expect(choices(busy: [sam]).next(after: alex) == maya)
        #expect(choices(busy: [sam]).previous(before: maya) == alex)
        #expect(choices(busy: [sam, maya]).next(after: alex) == alex)
        #expect(choices(busy: [alex, sam, maya]).next(after: alex) == nil)
        #expect(AskChoices([]).next(after: nil) == nil)
    }

    @Test func movesFromNoSelection() {
        #expect(choices().next(after: nil) == alex)
        #expect(choices().previous(before: nil) == maya)
    }

    @Test func numbersStayWithTheirBuddy() {
        #expect(choices(busy: [alex]).choice(numbered: 2) == sam)
        #expect(choices(busy: [alex]).choice(numbered: 1) == nil)
        #expect(choices().choice(numbered: 4) == nil)
        #expect(choices().choice(numbered: 0) == nil)
    }

    @Test func lastAskedIgnoresOtherEventsAndRemovedBuddies() {
        func event(_ kind: CoffeeEvent.Kind, _ id: UUID, minutesAgo: Double) -> CoffeeEvent {
            CoffeeEvent(kind: kind, buddyID: id, buddyName: "", date: .now.addingTimeInterval(-minutesAgo * 60))
        }
        let history = CoffeeHistory(events: [
            event(.youAnswered(.onMyWay), alex, minutesAgo: 1),
            event(.youAsked, maya, minutesAgo: 2),
            event(.youAsked, sam, minutesAgo: 3),
        ])
        #expect(history.lastAsked(among: [alex, sam, maya]) == maya)
        #expect(history.lastAsked(among: [alex, sam]) == sam)
        #expect(history.lastAsked(among: [alex]) == nil)
    }
}
