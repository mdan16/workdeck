import AppKit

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
