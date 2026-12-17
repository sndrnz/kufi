import AppKit
import Carbon.HIToolbox
import KufiCore

/// Listens for a global shortcut. Carbon's hot keys are old, but still the only way that needs
/// no Accessibility permission and keeps the key press from reaching the app in front.
@MainActor
final class HotKey {
    private let onPress: () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init(onPress: @escaping () -> Void) {
        self.onPress = onPress
    }

    isolated deinit {
        register(nil)
        if let handler { RemoveEventHandler(handler) }
    }

    /// Replaces the shortcut; `nil` turns it off.
    /// - Returns: `false` if macOS refused it.
    @discardableResult
    func register(_ shortcut: GlobalShortcut?) -> Bool {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        guard let shortcut else { return true }
        installHandler()
        // "Kufi"; there's only one, so its number doesn't matter.
        let id = EventHotKeyID(signature: 0x4B75_6669, id: 1)
        return RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.modifiers.carbonFlags, id,
                                   GetEventDispatcherTarget(), 0, &hotKey) == noErr
    }

    private func installHandler() {
        guard handler == nil else { return }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            // The handler is removed before this object goes away.
            let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            // Carbon calls this on the main thread.
            MainActor.assumeIsolated { hotKey.onPress() }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}

extension GlobalShortcut {
    /// What was pressed, while recording a shortcut.
    init(event: NSEvent) {
        self.init(keyCode: Int(event.keyCode), modifiers: Modifiers(event.modifierFlags))
    }

    /// E.g. "⌃⌥K", with the key named as on the current keyboard layout.
    @MainActor var label: String {
        modifiers.symbols + (Self.name(ofKey: keyCode) ?? Self.character(forKey: keyCode) ?? "Key \(keyCode)")
    }

    /// macOS uses it itself, e.g. for Spotlight, and wouldn't pass it on.
    var isUsedBySystem: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let hotKeys = list?.takeRetainedValue() as? [[String: Any]]
        else { return false }
        return hotKeys.contains {
            $0[kHISymbolicHotKeyEnabled] as? Bool == true
                && $0[kHISymbolicHotKeyCode] as? Int == keyCode
                && $0[kHISymbolicHotKeyModifiers] as? Int == Int(modifiers.carbonFlags)
        }
    }

    @MainActor private static func character(forKey keyCode: Int) -> String? {
        // Some input sources (e.g. Japanese) have no layout of their own.
        let sources = [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()]
        let layouts = sources.compactMap { source -> Data? in
            guard let source = source?.takeRetainedValue(),
                  let data = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
            else { return nil }
            return Unmanaged<CFData>.fromOpaque(data).takeUnretainedValue() as Data
        }
        guard let layout = layouts.first else { return nil }

        var deadKeys: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = layout.withUnsafeBytes { bytes in
            UCKeyTranslate(bytes.assumingMemoryBound(to: UCKeyboardLayout.self).baseAddress,
                           UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys,
                           characters.count, &length, &characters)
        }
        guard status == noErr else { return nil }
        let text = String(utf16CodeUnits: characters, count: length).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text.uppercased()
    }
}

private extension GlobalShortcut.Modifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.command) { insert(.command) }
    }

    var carbonFlags: UInt32 {
        var flags = 0
        if contains(.control) { flags |= controlKey }
        if contains(.option) { flags |= optionKey }
        if contains(.shift) { flags |= shiftKey }
        if contains(.command) { flags |= cmdKey }
        return UInt32(flags)
    }
}
