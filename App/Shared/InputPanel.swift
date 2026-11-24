import AppKit
import Carbon.HIToolbox

/// 前面のアプリをアクティブにしないまま、キー入力を受けられるパネル。
///
/// タイトルバーを持たせると、中身の高さが変わるたびにセーフエリアの再計算とウィンドウの
/// リサイズが繰り返され、AppKit が例外で落ちる。そのため枠なしにし、角丸と影は自前で描く。
final class InputPanel: NSPanel {
    var onResignKey: (() -> Void)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 160),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: true
        )
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    /// 日本語入力の変換中か。変換中は Enter や Esc を変換の確定・取り消しに使う。
    var isComposingText: Bool {
        (firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }

    /// メニューバーを持たないアプリでも、⌘X・⌘C・⌘V・⌘A・⌘Z が効くようにする。
    func performEditCommand(_ event: NSEvent) -> Bool {
        let shift = event.modifierFlags.contains(.shift)
        let action: Selector? = switch event.charactersIgnoringModifiers?.lowercased() {
        case "x": #selector(NSText.cut(_:))
        case "c": #selector(NSText.copy(_:))
        case "v": #selector(NSText.paste(_:))
        case "a": #selector(NSText.selectAll(_:))
        case "z": shift ? Selector(("redo:")) : Selector(("undo:"))
        default: nil
        }
        guard let action else { return false }
        return NSApp.sendAction(action, to: nil, from: nil)
    }
}

extension NSEvent {
    /// 一覧の上下の移動：↑ と ⌃P は -1、↓ と ⌃N は 1。それ以外は nil。
    /// ⌃P・⌃N はキーの位置ではなく文字で判定する（キーボードの配列によらず効くように）。
    var listMove: Int? {
        switch Int(keyCode) {
        case kVK_UpArrow: return -1
        case kVK_DownArrow: return 1
        default: break
        }
        guard modifierFlags.contains(.control) else { return nil }
        switch charactersIgnoringModifiers?.lowercased() {
        case "p": return -1
        case "n": return 1
        default: return nil
        }
    }
}
