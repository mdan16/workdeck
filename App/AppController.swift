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
    @ObservationIgnored private(set) lazy var replyChecks = ReplyCheckWatcher(settings: settings, mode: mode, clock: clock)
    @ObservationIgnored private(set) lazy var miniWindow = MiniWindowController(
        settings: settings,
        timer: timer,
        checks: replyChecks,
        mode: mode,
        actions: MiniWindowActions(
            openInbox: { [weak self] in self?.inboxPanel.show() },
            pickTask: { [weak self] in self?.taskPicker.show() },
            openPlan: { [weak self] in self?.planWindow.show() },
            openClosing: { [weak self] in self?.closingWindow.show() },
            openSettings: { [weak self] in self?.settingsWindow.show() }
        )
    )
    @ObservationIgnored private(set) lazy var nudge = NudgeController(mode: mode, clock: clock) { [weak self] in
        self?.inboxPanel.show()
    }

    @ObservationIgnored private(set) lazy var settingsWindow = SettingsWindowController(controller: self)
    @ObservationIgnored private(set) lazy var planWatcher = PlanWatcher(
        settings: settings, mode: mode, timer: timer, nudge: nudge, clock: clock)
    @ObservationIgnored private(set) lazy var closingWindow: ClosingWindowController = {
        let model = ClosingModel(settings: settings, clock: clock)
        model.chooseDestination = { [weak self] in self?.destinationPicker.show() }
        return ClosingWindowController(model: model)
    }()
    @ObservationIgnored private(set) lazy var destinationPicker = Pickers.destinationNote(settings: settings) { [weak self] path in
        await self?.closingWindow.model.move(to: path)
    }
    @ObservationIgnored private(set) lazy var planWindow = PlanWindowController(model: PlanModel(settings: settings, clock: clock))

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
            nudge.show("集中の\(mode.state.focusLength)分が終わりました", actions: [
                NudgeController.Action(title: "通常に戻る") { [weak self] in
                    self?.nudge.hide()
                    self?.mode.select(.normal)
                },
            ])
        }
        mode.load()
        miniWindow.start()
        nudge.start()
        replyChecks.onSurfaced = { [weak self] count in
            guard let self else { return }
            nudge.show("返信の確認の時刻です（\(count)件）", actions: [
                NudgeController.Action(title: "確認する") { [weak self] in
                    self?.nudge.hide()
                    self?.inboxPanel.show()
                },
            ])
        }
        // 集中・会議モードが終わったら、待たせていた返信確認をすぐに出す
        mode.onModeChanged = { [weak self] mode in
            self?.replyChecks.refresh()
            // 締めモードにしたら、締めの手順を出す
            if mode == .closing {
                self?.closingWindow.show()
            }
        }
        replyChecks.start()
        planWatcher.start()
    }

    func setMiniWindowVisible(_ visible: Bool) {
        settings.showMiniWindow = visible
        miniWindow.update()
    }

    func setMiniWindowCorner(_ corner: MiniWindowCorner) {
        settings.miniWindowCorner = corner
        // 隅を選び直したら、ドラッグで動かした場所は忘れる
        settings.miniWindowOrigin = nil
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
            replyChecks.refresh()
        }
    }
}
