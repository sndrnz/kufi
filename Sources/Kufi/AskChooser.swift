import AppKit
import KufiCore
import Observation

/// What's selected in the chooser that the global shortcut opens, and what its keys do.
@MainActor
@Observable
final class AskChooser {
    private(set) var selection: Buddy.ID?
    @ObservationIgnored private let model: CoffeeModel
    @ObservationIgnored private let onClose: () -> Void

    init(model: CoffeeModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
        selection = model.askChoices.initialSelection(lastAsked: model.lastAsked)
    }

    /// Closes the chooser and asks, unless they're busy.
    func ask(_ id: Buddy.ID?) {
        guard let id, model.askChoices.isAvailable(id) else {
            NSSound.beep()
            return
        }
        onClose()
        model.askForCoffee(id, confirm: true)
    }

    func handle(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        if modifiers == .command, ["w", "."].contains(event.charactersIgnoringModifiers) {
            onClose()
            return
        }
        guard modifiers.isEmpty else { return }

        switch event.specialKey {
        case .downArrow?, .tab?:
            selection = model.askChoices.next(after: selection)
            return
        case .upArrow?, .backTab?:
            selection = model.askChoices.previous(before: selection)
            return
        default:
            break
        }

        // Holding a key down, maybe since before the chooser opened, must not ask anyone.
        guard !event.isARepeat else { return }
        switch event.specialKey {
        case .carriageReturn?, .enter?, .newline?:
            ask(selection)
        default:
            if event.keyCode == 53 {  // Esc
                onClose()
            } else if let number = Self.number(of: event), number <= model.buddies.count {
                ask(model.askChoices.choice(numbered: number))
            }
        }
    }

    /// 1–9, also on keyboards that need Shift for digits (e.g. French).
    private static func number(of event: NSEvent) -> Int? {
        let digitRow: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9]
        let typed = event.characters.flatMap { Int($0) }
        return (typed ?? digitRow[event.keyCode]).flatMap { (1...9).contains($0) ? $0 : nil }
    }
}
