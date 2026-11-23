import AppKit
import Carbon.HIToolbox

/// グローバルショートカットのキーと修飾キー。
struct Shortcut: Equatable, Codable {
    var keyCode: UInt16
    /// `NSEvent.ModifierFlags` の rawValue（⌘⌥⌃⇧ のみ）。
    var modifiers: UInt
    /// 表示用のキー名（「Space」「K」など）。
    var keyLabel: String

    static let `default` = Shortcut(keyCode: UInt16(kVK_Space), modifiers: NSEvent.ModifierFlags.option.rawValue, keyLabel: "Space")

    static let relevantModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    init(keyCode: UInt16, modifiers: UInt, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    /// 押されたキーから作る。⌘⌥⌃ のどれも含まないものは、普段の入力とぶつかるため受け付けない。
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(Self.relevantModifiers)
        guard !flags.intersection([.command, .option, .control]).isEmpty else { return nil }
        keyCode = event.keyCode
        modifiers = flags.rawValue
        keyLabel = Self.label(for: event)
    }

    var modifierFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiers)
    }

    var carbonModifiers: UInt32 {
        var result: UInt32 = 0
        if modifierFlags.contains(.command) { result |= UInt32(cmdKey) }
        if modifierFlags.contains(.option) { result |= UInt32(optionKey) }
        if modifierFlags.contains(.control) { result |= UInt32(controlKey) }
        if modifierFlags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    var displayString: String {
        var result = ""
        if modifierFlags.contains(.control) { result += "⌃" }
        if modifierFlags.contains(.option) { result += "⌥" }
        if modifierFlags.contains(.shift) { result += "⇧" }
        if modifierFlags.contains(.command) { result += "⌘" }
        return result + keyLabel
    }

    private static let specialKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_Escape: "Esc",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    private static func label(for event: NSEvent) -> String {
        if let special = specialKeys[Int(event.keyCode)] {
            return special
        }
        return event.charactersIgnoringModifiers?.uppercased() ?? "?"
    }
}
