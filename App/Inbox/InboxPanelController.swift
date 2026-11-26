import AppKit
import Carbon.HIToolbox
import SwiftUI
import WorkdeckCore

/// 受け箱パネルの表示とキーボード操作。
@MainActor
final class InboxPanelController {
    private let settings: AppSettings
    private let clipboard: ClipboardWatcher
    private let clock: any WorkdeckClock
    private let chooseVault: () -> Void
    private let pickTask: () -> Void
    private let chooseMeetingNote: () -> Void
    let model: InboxPanelModel

    private var panel: InputPanel?
    private var keyMonitor: Any?
    private var closeTask: Task<Void, Never>?
    /// 「返信あり・作業が発生」で作っている新しいタスクの元の返信確認。保存したら完了にする。
    private var followUpOf: LocatedTask?

    init(
        settings: AppSettings, clipboard: ClipboardWatcher, clock: any WorkdeckClock, board: BoardModel,
        chooseVault: @escaping () -> Void, pickTask: @escaping () -> Void, chooseMeetingNote: @escaping () -> Void
    ) {
        self.settings = settings
        self.clipboard = clipboard
        self.clock = clock
        self.chooseVault = chooseVault
        self.pickTask = pickTask
        self.chooseMeetingNote = chooseMeetingNote
        model = InboxPanelModel(clock: clock, board: board)
        board.onFollowUp = { [weak self] check in
            self?.startFollowUp(check)
        }
    }

    /// 返信確認で選べる確認枠を、今の時刻から作り直す。
    private func updateSlotOptions() {
        model.form.setSlotOptions(CheckSlotChoice.options(now: clock.now(), schedule: settings.checkSlots, calendar: .current))
    }

    /// 返信確認のタイトルとリンクを入れた入力欄にして、新しいタスクを書いてもらう。
    private func startFollowUp(_ check: DueCheck) {
        model.reset(form: ReplyChecks.followUpForm(for: check.task), needsVault: false)
        updateSlotOptions()
        model.status = .note("新しいタスクを書いて Enter で受け箱に入れます。元の返信確認は完了にします")
        followUpOf = check.task
        applyFocus()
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
        updateSlotOptions()
        followUpOf = nil
        model.board.clearDone()
        model.board.reload()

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
        let saver = InboxSaver(vaultRoot: vaultURL, schedule: settings.checkSlots, clock: clock)
        model.status = .saving

        Task {
            // NSFileCoordinator は iCloud の同期待ちで止まることがあるため、メインスレッドの外で書く
            let result = await Task.detached { Result { try saver.save(form) } }.value
            switch result {
            case .success:
                model.status = .saved
                if let original = followUpOf {
                    model.board.finishFollowUp(original)
                    followUpOf = nil
                }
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
        if panel.isComposingText {
            return false
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            // 一覧で ⌘Enter を押したら、選んでいるタスクを完了にする（もう一度押すと戻す）
            if model.focus == .board, !model.needsVault,
               [kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(event.keyCode)) {
                model.board.toggleDoneSelected()
                return true
            }
            // ⌘1〜⌘4 でモードを切り替える
            if let digit = event.charactersIgnoringModifiers.flatMap(Int.init), (1...WorkMode.allCases.count).contains(digit) {
                model.board.mode.select(WorkMode.allCases[digit - 1])
                return true
            }
            return panel.performEditCommand(event)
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

        if keyCode == kVK_Tab {
            model.moveFocus(backward: flags.contains(.shift))
            applyFocus()
            return true
        }
        switch model.focus {
        case .board:
            return handleBoard(event)
        case .focusLength:
            let board = model.board
            if let offset = event.listMove {
                board.stepFocusLength(offset)
                return true
            }
            switch keyCode {
            case kVK_LeftArrow, kVK_RightArrow:
                board.stepFocusLength(keyCode == kVK_LeftArrow ? -1 : 1)
                return true
            case kVK_Return, kVK_ANSI_KeypadEnter:
                if board.customFocusSelected {
                    board.beginCustomFocus()
                    model.boardFocus = .focusMinutes
                }
                return true
            default:
                return false
            }
        case .focusMinutes:
            guard keyCode == kVK_Return || keyCode == kVK_ANSI_KeypadEnter else { return false }
            if model.board.applyCustomFocus() {
                model.boardFocus = .focusLength
                applyFocus()
            }
            return true
        case .nextStep:
            guard keyCode == kVK_Return || keyCode == kVK_ANSI_KeypadEnter else { return false }
            model.board.saveNextStep()
            return true
        case .meetingTitle:
            guard keyCode == kVK_Return || keyCode == kVK_ANSI_KeypadEnter else { return false }
            model.board.saveMeetingTitle()
            return true
        case .form:
            break
        }

        // 種類と確認枠の欄では、← → と同じように ⌃P・⌃N でも選ぶ
        if model.form.focus == .kind || model.form.focus == .slot,
           event.modifierFlags.contains(.control), let offset = event.listMove {
            model.form.step(offset)
            return true
        }

        switch keyCode {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            save()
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

    /// 一覧で ↑↓（⌃P・⌃N）を選び、⌥↑↓ で「今日」の順番を変え、Enter で計測を始める。
    private func handleBoard(_ event: NSEvent) -> Bool {
        let board = model.board
        // 返信確認を選んでいるときは、数字キーでボタンを押す
        if let check = board.selectedCheck, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
           let key = event.charactersIgnoringModifiers.flatMap(Int.init) {
            let actions = board.actions(for: check)
            guard actions.indices.contains(key - 1) else { return false }
            if actions[key - 1].enabled {
                actions[key - 1].perform()
            }
            return true
        }
        if let offset = event.listMove {
            event.modifierFlags.contains(.option) ? board.moveSelectedToday(by: offset) : board.moveSelection(by: offset)
            return true
        }
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard let task = board.selected else { return true }
            Task {
                if let error = await board.timer.begin(task) {
                    model.status = .error(error)
                } else {
                    close()
                }
            }
        default:
            return false
        }
        return true
    }

    private func applyFocus() {
        switch model.focus {
        case .form(.title):
            model.titleFocusRequest += 1
        case .nextStep:
            model.nextStepFocusRequest += 1
        case .meetingTitle:
            model.meetingTitleFocusRequest += 1
        case .focusMinutes:
            model.board.customFocusRequest += 1
        case .form, .board, .focusLength:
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

    private func makePanel() -> InputPanel {
        let panel = InputPanel()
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
        } pickTask: { [weak self] in
            self?.close()
            self?.pickTask()
        } chooseMeetingNote: { [weak self] in
            self?.close()
            self?.chooseMeetingNote()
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
