import AppKit
import Carbon.HIToolbox
import SwiftUI
import WorkdeckCore

/// 前面のアプリをアクティブにしないまま、キー入力を受けられるパネル。
///
/// タイトルバーを持たせると、中身の高さが変わるたびにセーフエリアの再計算とウィンドウの
/// リサイズが繰り返され、AppKit が例外で落ちる。そのため枠なしにし、角丸と影は自前で描く。
final class InboxPanel: NSPanel {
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
}

/// 受け箱パネルの表示とキーボード操作。
@MainActor
final class InboxPanelController {
    private let settings: AppSettings
    private let clipboard: ClipboardWatcher
    private let clock: any WorkdeckClock
    private let chooseVault: () -> Void
    let model: InboxPanelModel

    private var panel: InboxPanel?
    private var keyMonitor: Any?
    private var closeTask: Task<Void, Never>?

    init(settings: AppSettings, clipboard: ClipboardWatcher, clock: any WorkdeckClock, chooseVault: @escaping () -> Void) {
        self.settings = settings
        self.clipboard = clipboard
        self.clock = clock
        self.chooseVault = chooseVault
        model = InboxPanelModel(clock: clock)
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func toggle() {
        isVisible ? close() : show()
    }

    func show() {
        closeTask?.cancel()
        let suggestion = clipboard.latestCopy().flatMap {
            ClipboardSuggestion.make(text: $0.text, copiedAt: $0.copiedAt, now: clock.now())
        }
        model.reset(form: InboxForm(suggestion: suggestion), needsVault: settings.vaultURL == nil)

        let panel = self.panel ?? makePanel()
        position(panel)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        model.titleFocusRequest += 1
    }

    func close() {
        closeTask?.cancel()
        removeKeyMonitor()
        panel?.orderOut(nil)
    }

    // MARK: - 保存

    private func save() {
        guard let vaultURL = settings.vaultURL, model.status != .saving else { return }
        let form = model.form
        let saver = InboxSaver(vaultRoot: vaultURL, clock: clock)
        model.status = .saving

        Task {
            // NSFileCoordinator は iCloud の同期待ちで止まることがあるため、メインスレッドの外で書く
            let result = await Task.detached { Result { try saver.save(form) } }.value
            switch result {
            case .success:
                model.status = .saved
                closeTask = Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    if !Task.isCancelled { close() }
                }
            case .failure(InboxFormError.emptyTitle):
                model.status = .error("タイトルを入れてください")
                model.form.setFocus(.title)
                applyFocus()
            case .failure(let error):
                model.status = .error("保存できませんでした（\(error)）")
            }
        }
    }

    // MARK: - キーボード

    /// キーを処理したら true（パネルにはそれ以上渡さない）。
    private func handle(_ event: NSEvent) -> Bool {
        guard let panel, event.window === panel else { return false }
        // 日本語入力の変換中は、Enter や Esc を変換の確定・取り消しに使う
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() {
            return false
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            return performEditCommand(event)
        }

        let keyCode = Int(event.keyCode)
        if keyCode == kVK_Escape {
            close()
            return true
        }
        if model.needsVault {
            return false
        }
        if model.status == .saved || model.status == .saving {
            return true
        }

        switch keyCode {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            save()
            return true
        case kVK_Tab:
            model.form.moveFocus(backward: flags.contains(.shift))
            applyFocus()
            return true
        case kVK_LeftArrow, kVK_RightArrow:
            guard model.form.focus == .kind || model.form.focus == .slot else { return false }
            model.form.step(keyCode == kVK_LeftArrow ? -1 : 1)
            return true
        case kVK_Delete, kVK_ForwardDelete:
            guard model.form.focus == .link else { return false }
            model.form.removeLink()
            applyFocus()
            return true
        default:
            return false
        }
    }

    /// メニューバーを持たないアプリでも、⌘X・⌘C・⌘V・⌘A・⌘Z が効くようにする。
    private func performEditCommand(_ event: NSEvent) -> Bool {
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

    private func applyFocus() {
        if model.form.focus == .title {
            model.titleFocusRequest += 1
        } else {
            panel?.makeFirstResponder(nil)
        }
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                self?.handle(event) ?? false
            }
            return handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
    }

    // MARK: - パネル

    private func makePanel() -> InboxPanel {
        let panel = InboxPanel()
        let view = InboxPanelView(model: model) { [weak self] in
            guard let self else { return }
            close()
            chooseVault()
            if settings.vaultURL != nil {
                show()
            }
        } onHeightChange: { [weak self] height in
            // 描画の途中でウィンドウの大きさを変えると再帰して落ちるため、次の周回で変える
            DispatchQueue.main.async {
                self?.resize(height: height)
            }
        }
        // NSHostingController にウィンドウの大きさを任せると、リンクの札の更新でレイアウトが
        // 再帰して落ちるため、大きさは resize(height:) で自前で合わせる
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = []
        panel.contentViewController = hosting
        panel.setContentSize(hosting.view.fittingSize)
        panel.onResignKey = { [weak self] in
            MainActor.assumeIsolated {
                // 他の場所をクリックしたら閉じる
                self?.close()
            }
        }
        self.panel = panel
        return panel
    }

    /// マウスのある画面の、上から 1/4 あたりの中央に出す。
    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        let frame = screen.visibleFrame
        let width = panel.frame.width
        panel.setFrameTopLeftPoint(NSPoint(x: frame.midX - width / 2, y: frame.maxY - frame.height * 0.22))
    }

    /// 上端の位置を保ったまま高さを合わせる。
    private func resize(height: CGFloat) {
        guard let panel, abs(panel.frame.height - height) > 0.5 else { return }
        var frame = panel.frame
        frame.origin.y += frame.height - height
        frame.size.height = height
        panel.setFrame(frame, display: true)
    }
}
