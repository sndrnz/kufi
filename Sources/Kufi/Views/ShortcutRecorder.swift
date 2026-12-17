import AppKit
import KufiCore
import SwiftUI

/// Settings → General → Shortcut.
struct ShortcutSection: View {
    @Environment(CoffeeModel.self) private var model
    @State private var problem: String?

    var body: some View {
        @Bindable var settings = model.settings

        SettingsSection("Shortcut") {
            SettingsRow("Ask for coffee", subtitle: "Choose who to ask, from any app") {
                ShortcutRecorder(shortcut: $settings.askShortcut, problem: $problem) { isRecording in
                    model.pauseShortcut(isRecording)
                }
            } below: {
                if let text = problem ?? (model.isShortcutRefused ? "macOS didn't accept this shortcut. Try another one." : nil) {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Shows a shortcut; click it and press the keys for a new one.
private struct ShortcutRecorder: View {
    @Binding var shortcut: GlobalShortcut?
    @Binding var problem: String?
    let onRecording: (Bool) -> Void

    @State private var monitor: Any?
    @State private var hovering = false

    private var isRecording: Bool { monitor != nil }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                isRecording ? stop() : start()
            } label: {
                Text(isRecording ? "Press keys…" : shortcut?.label ?? "Record Shortcut")
            }
            .buttonStyle(CapsuleButtonStyle())
            .onHover { hovering = $0 }
            .help(isRecording ? "Esc cancels" : "Click, then press the keys you want to use")

            if shortcut != nil, !isRecording {
                Button {
                    shortcut = nil
                    problem = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove the shortcut")
                .accessibilityLabel("Remove the shortcut")
            }
        }
        .fixedSize()
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func start() {
        problem = nil
        onRecording(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { event in
            if event.type == .keyDown {
                record(event)
                return nil
            }
            // A click on the button itself stops through its action.
            if !hovering { stop() }
            return event
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        onRecording(false)
    }

    private func record(_ event: NSEvent) {
        let pressed = GlobalShortcut(event: event)
        if pressed.keyCode == 53, pressed.modifiers.isEmpty {  // Esc
            problem = nil
            stop()
            return
        }
        // Keeps recording after a problem, so you can try another one right away.
        switch pressed.problem {
        case .needsMoreModifiers:
            problem = "Add another modifier key, e.g. ⌃⌥ together, so it doesn't clash with typing and other apps."
        case .typesCharacters:
            problem = "\(pressed.modifiers.symbols) types special characters. Add ⌃ or ⌘."
        case nil where pressed.isUsedBySystem:
            problem = "macOS already uses \(pressed.label). Try another one."
        case nil:
            problem = nil
            shortcut = pressed
            stop()
        }
    }
}
