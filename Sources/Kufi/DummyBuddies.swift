#if DEBUG || KUFI_DEV
import Foundation
import KufiCore

/// Made-up coffee buddies for trying things out in Kufi Dev; releases don't contain them.
/// `NtfyClient` hands them their messages instead of sending them, and they answer by
/// themselves after a few seconds, so nothing goes online.
@MainActor
enum DummyBuddies {
    private enum Behavior: String, CaseIterable {
        case onMyWay, fiveMinutes, notNow, snoozed, silent, asksBack, callsOff, unreachable, longName, tenth

        var name: String {
            switch self {
            case .onMyWay: "Alex: let's go"
            case .fiveMinutes: "Sam: in 5 min"
            case .notNow: "Maya: not now"
            case .snoozed: "Noah: snoozed"
            case .silent: "Lea: no answer"
            case .asksBack: "Ben: asks you back"
            case .callsOff: "Zoe: calls it off"
            case .unreachable: "Tim: can't be reached"
            case .longName: "Maximiliana von Hohenlohe-Langenburg"
            // Has no number key in the chooser.
            case .tenth: "Ida: let's go"
            }
        }

        var channel: Channel { Channel(server: DummyBuddies.server, topic: "dummy-\(rawValue)")! }
    }

    private struct Unreachable: LocalizedError {
        var errorDescription: String? { "Tim is never online." }
    }

    /// `.invalid` never exists, so a message couldn't reach anyone by accident.
    private nonisolated static let server = URL(string: "http://dummies.invalid")!

    static func owns(_ channel: Channel) -> Bool { channel.server == server }

    static var all: [Buddy] {
        Behavior.allCases.map {
            Buddy(channel: $0.channel, name: $0.name, peerID: $0.rawValue, origin: .youAdded)
        }
    }

    /// What a dummy does with a message from you.
    /// - Parameter send: called with their messages.
    static func receive(_ message: KufiMessage, on channel: Channel,
                        send: @escaping @MainActor (NtfyEvent) -> Void) throws {
        guard message.kind == .request,
              let behavior = Behavior.allCases.first(where: { $0.channel == channel })
        else { return }

        func reply(_ kind: KufiMessage.Kind, _ answer: CoffeeAnswer? = nil, id: String = message.requestID,
                   after seconds: Double = 4) {
            let reply = KufiMessage(kind: kind, requestID: id, senderID: behavior.rawValue,
                                    senderName: behavior.name, answer: answer)
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                send(NtfyEvent(id: UUID().uuidString, time: Int(Date.now.timeIntervalSince1970), event: "message",
                               topic: channel.topic, message: reply.encoded()))
            }
        }

        switch behavior {
        case .onMyWay, .longName, .tenth: reply(.reply, .onMyWay)
        case .fiveMinutes: reply(.reply, .fiveMinutes)
        case .notNow: reply(.reply, .cantRightNow)
        case .snoozed: reply(.reply, .snoozed, after: 0.5)
        case .silent: break
        case .asksBack:
            reply(.reply, .cantRightNow)
            // Enough time to open the chooser and see the request close it.
            reply(.request, id: UUID().uuidString, after: 12)
        case .callsOff:
            reply(.reply, .fiveMinutes)
            reply(.cancel, after: 14)
        case .unreachable: throw Unreachable()
        }
    }
}

extension CoffeeModel {
    var hasDummyBuddies: Bool { buddies.contains { DummyBuddies.owns($0.channel) } }

    func addDummyBuddies() {
        DummyBuddies.all.forEach(settings.addBuddy)
    }

    func removeDummyBuddies() {
        buddies.filter { DummyBuddies.owns($0.channel) }.forEach { removeBuddy($0.id) }
    }
}
#endif
