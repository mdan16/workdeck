import AppKit
import Observation
import WorkdeckCore

/// アプリ全体の部品をつなぐ。
@MainActor
@Observable
final class AppController {
    let clock: any WorkdeckClock = SystemClock()
    let settings = AppSettings()
    @ObservationIgnored private(set) lazy var clipboard = ClipboardWatcher(clock: clock)
    let timer: TimerController
    let mode: ModeController
    @ObservationIgnored private(set) lazy var board = BoardModel(settings: settings, mode: mode, timer: timer, clock: clock)
    @ObservationIgnored private(set) lazy var inboxPanel = InboxPanelController(
        settings: settings, clipboard: clipboard, clock: clock, board: board,
        chooseVault: { [weak self] in self?.chooseVault() },
        pickTask: { [weak self] in self?.taskPicker.show() },
        chooseMeetingNote: { [weak self] in self?.meetingNotePicker.show() }
    )
    @ObservationIgnored private(set) lazy var taskPicker = Pickers.task(settings: settings, timer: timer, clock: clock)
    @ObservationIgnored private(set) lazy var meetingNotePicker = Pickers.meetingNote(settings: settings, mode: mode)
    @ObservationIgnored private(set) lazy var miniWindow = MiniWindowController(
        settings: settings,
        timer: timer,
        mode: mode,
        openInbox: { [weak self] in self?.inboxPanel.show() },
        pickTask: { [weak self] in self?.taskPicker.show() }
    )
    @ObservationIgnored private(set) lazy var nudge = NudgeController(mode: mode, clock: clock) { [weak self] in
        self?.inboxPanel.show()
    }

    @ObservationIgnored private(set) lazy var settingsWindow = SettingsWindowController(controller: self)

    init() {
        timer = TimerController(settings: settings, clock: clock)
        mode = ModeController(settings: settings, timer: timer, clock: clock)
    }

    /// 起動時にショートカットを登録できたか。
    private(set) var shortcutRegistered = true

    func start() {
        clipboard.start()
        HotKeyCenter.shared.onPress = { [weak self] in
            self?.inboxPanel.toggle()
        }
        shortcutRegistered = HotKeyCenter.shared.register(settings.shortcut)
        timer.start()
        mode.onNeedsTask = { [weak self] in self?.taskPicker.show() }
        mode.onFocusEnded = { [weak self] in
            guard let self else { return }
            nudge.show("集中の50分が終わりました", actions: [
                NudgeController.Action(title: "通常に戻る") { [weak self] in
                    self?.nudge.hide()
                    self?.mode.select(.normal)
                },
            ])
        }
        mode.load()
        miniWindow.start()
        nudge.start()
    }

    func setMiniWindowVisible(_ visible: Bool) {
        settings.showMiniWindow = visible
        miniWindow.update()
    }

    func setMiniWindowCorner(_ corner: MiniWindowCorner) {
        settings.miniWindowCorner = corner
        miniWindow.update()
    }

    /// 登録できなければ元のショートカットに戻して false を返す。
    func changeShortcut(_ shortcut: Shortcut) -> Bool {
        if HotKeyCenter.shared.register(shortcut) {
            settings.shortcut = shortcut
            shortcutRegistered = true
            return true
        }
        shortcutRegistered = HotKeyCenter.shared.register(settings.shortcut)
        return false
    }

    /// 設定画面でキーを記録している間は、今のショートカットを外す。
    func suspendShortcut() {
        HotKeyCenter.shared.unregister()
    }

    func resumeShortcut() {
        shortcutRegistered = HotKeyCenter.shared.register(settings.shortcut)
    }

    /// 以前の workdeck が付けた `^tXXXX` を 🆔 に移し替える。書き換える数を見せて確かめてから行う。
    func migrateIDs() {
        guard let root = settings.vaultURL else { return }
        Task {
            let planned = await Task.detached { Result { try IDMigration.plan(Vault(root: root)) } }.value
            NSApp.activate()
            let report: IDMigration.Report
            switch planned {
            case .success(let value):
                report = value
            case .failure(let error):
                showAlert("Vaultを読み込めませんでした", detail: "\(error)")
                return
            }
            guard !report.isEmpty else {
                showAlert("移し替える ID はありません", detail: "^t から始まる5文字のブロックIDは見つかりませんでした。")
                return
            }

            let alert = NSAlert()
            alert.messageText = "^t から始まる ID を 🆔 に移し替えます"
            var detail = "タスク \(report.converted + report.removed)件と、作業時間の記録 \(report.workLogLines)行を書き換えます（\(report.files.count)ファイル）。"
            if report.otherReferences > 0 {
                detail += "\n\nノートの中に #^tXXXX へのリンクが \(report.otherReferences)件あります。移し替えるとリンクが切れます。"
            }
            alert.informativeText = detail
            alert.addButton(withTitle: "移し替える")
            alert.addButton(withTitle: "やめる")
            guard alert.runModal() == .alertFirstButtonReturn else { return }

            let result = await Task.detached {
                Result { try IDMigration.run(Vault(root: root), state: StateStore(vaultRoot: root)) }
            }.value
            switch result {
            case .success(let done):
                showAlert("移し替えました", detail: "タスク \(done.converted + done.removed)件と、作業時間の記録 \(done.workLogLines)行を書き換えました。")
                timer.reload()
                board.reload()
            case .failure(let error):
                showAlert("移し替えられませんでした", detail: "途中まで書き換えたファイルがあります。もう一度実行すると続きから移し替えます。\n\n\(error)")
            }
        }
    }

    private func showAlert(_ message: String, detail: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.runModal()
    }

    func chooseVault() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "選ぶ"
        panel.message = "ObsidianのVaultのフォルダを選んでください"
        panel.directoryURL = settings.vaultURL
        if panel.runModal() == .OK, let url = panel.url {
            settings.vaultURL = url
            timer.reload()
            mode.load()
        }
    }
}
