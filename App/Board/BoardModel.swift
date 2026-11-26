import AppKit
import Observation
import WorkdeckCore

/// パネルの下半分に出す、モードごとのタスク。
@MainActor
@Observable
final class BoardModel {
    private(set) var tasks: [LocatedTask] = []
    private(set) var checks: [String: ReplyCheck] = [:]
    private(set) var order: [String] = []
    private(set) var nextSteps: [String: String] = [:]
    private(set) var workLogTotals = WorkLogTotals()
    private(set) var loading = false
    private(set) var message: String?
    /// 選べるタスク（`selectable`）の中で選んでいる位置。
    var selection = 0
    /// パネルを開いているあいだに完了にしたタスク（パス#ブロックID）。閉じるまでは取り消し線で残す。
    private(set) var doneKeys: Set<String> = []
    var nextStepDraft = ""
    /// 集中する長さで「自由…」を選んでいるか。
    var customFocusSelected = false
    var customFocusDraft = ""
    /// 「自由…」の入力欄へフォーカスを移す。
    var customFocusRequest = 0
    var meetingTitleDraft = ""

    let mode: ModeController
    let timer: TimerController
    let clock: any WorkdeckClock
    private let settings: AppSettings
    /// 「返信あり・作業が発生」：受け箱パネルにタイトルとリンクを入れる。
    @ObservationIgnored var onFollowUp: ((DueCheck) -> Void)?

    init(settings: AppSettings, mode: ModeController, timer: TimerController, clock: any WorkdeckClock) {
        self.settings = settings
        self.mode = mode
        self.timer = timer
        self.clock = clock
    }

    /// 締めの一覧に出す最大件数（区画ごと）。
    static let listLimit = 8

    var today: TaskDate {
        TaskDate(date: clock.now(), calendar: .current)
    }

    // MARK: - 区画

    /// 表示に使うタスク。パネルを開いているあいだに完了にしたものは、未完了として扱って一覧に残す。
    private var shownTasks: [LocatedTask] {
        guard !doneKeys.isEmpty else { return tasks }
        return tasks.map { located in
            guard located.task.status == .done, isDone(located) else { return located }
            var copy = located
            copy.task.markOpen()
            return copy
        }
    }

    var dueChecks: [DueCheck] {
        DisplayRules.surfacedChecks(shownTasks, checks: checks, now: clock.now(), mode: mode.mode)
    }

    /// 時刻は来たが、集中・会議モードなので待たせている返信確認の数。
    var heldCheckCount: Int {
        mode.mode.holdsReplyChecks ? DisplayRules.dueChecks(shownTasks, checks: checks, now: clock.now()).count : 0
    }

    /// 選んでいるのが浮上した返信確認なら、その確認。
    var selectedCheck: DueCheck? {
        guard let selected else { return nil }
        return dueChecks.first { $0.task.path == selected.path && $0.task.line == selected.line }
    }

    var todayAll: [LocatedTask] {
        DisplayRules.today(shownTasks, today: today, order: order)
    }

    /// 一覧にいるあいだは「今日」をすべて出す（隠れていたタスクも並べ替えられるようにするため）。
    var showsAllToday = false

    /// 表示する「今日」。ふだんは最大5件。
    var todayShown: [LocatedTask] {
        showsAllToday ? todayAll : Array(todayAll.prefix(DisplayRules.todayLimit))
    }

    var waiting: [LocatedTask] { DisplayRules.waiting(shownTasks) }
    var replying: [LocatedTask] { DisplayRules.replying(shownTasks) }
    var inbox: [LocatedTask] { DisplayRules.inbox(shownTasks) }
    var tomorrow: [LocatedTask] { DisplayRules.tomorrow(shownTasks, today: today) }

    /// パネルを開いているあいだに完了にしたか。
    func isDone(_ located: LocatedTask) -> Bool {
        Self.doneKey(path: located.path, taskID: located.task.taskID).map(doneKeys.contains) ?? false
    }

    private static func doneKey(path: String, taskID: String?) -> String? {
        taskID.map { path + "#" + $0 }
    }

    /// 計測中のタスク（今の1件）。
    var current: LocatedTask? {
        guard let session = timer.session else { return nil }
        return tasks.first { $0.path == session.path && $0.task.taskID == session.taskID }
    }

    var currentNextStep: String? {
        timer.session.flatMap { nextSteps[$0.taskID] }
    }

    /// ↑↓で選べるタスク（表示している順）。
    var selectable: [LocatedTask] {
        switch mode.mode {
        case .normal: dueChecks.map(\.task) + todayShown
        case .focus, .meeting: []
        case .closing: [inbox, replying, waiting, tomorrow].flatMap { $0.prefix(Self.listLimit) }
        }
    }

    var selected: LocatedTask? {
        let items = selectable
        return items.indices.contains(selection) ? items[selection] : nil
    }

    func isSelected(_ task: LocatedTask, focused: Bool) -> Bool {
        focused && selected.map { $0.path == task.path && $0.line == task.line } == true
    }

    // MARK: - 集中する長さ

    /// 集中する長さの選択肢（設定の選択肢と、今の長さ）。
    var focusOptions: [Int] {
        Array(Set(settings.focusChoices + [mode.state.focusLength])).sorted()
    }

    /// ← → で選ぶ。選択肢の最後に「自由…」がある。
    func stepFocusLength(_ offset: Int) {
        let options = focusOptions
        let count = options.count + 1
        let index = customFocusSelected ? options.count : (options.firstIndex(of: mode.state.focusLength) ?? 0)
        let next = ((index + offset) % count + count) % count
        if next == options.count {
            customFocusSelected = true
        } else {
            chooseFocus(options[next])
        }
    }

    func chooseFocus(_ minutes: Int) {
        customFocusSelected = false
        mode.setFocusMinutes(minutes)
    }

    /// 「自由…」を選んで、入力欄に移る。
    func beginCustomFocus() {
        customFocusSelected = true
        customFocusDraft = String(mode.state.focusLength)
        customFocusRequest += 1
    }

    /// 「自由…」に入れた分を使う。読めなければ false。
    @discardableResult
    func applyCustomFocus() -> Bool {
        guard let minutes = Int(customFocusDraft.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "分", with: "")),
              WorkMode.focusMinutesRange.contains(minutes)
        else {
            message = "集中する長さは\(WorkMode.focusMinutesRange.lowerBound)〜\(WorkMode.focusMinutesRange.upperBound)分で入れてください"
            return false
        }
        message = nil
        chooseFocus(minutes)
        return true
    }

    // MARK: - 読み書き

    func reload() {
        guard let root = settings.vaultURL else {
            tasks = []
            return
        }
        loading = true
        let clock = clock
        let location = DailyNoteLocation.load(vaultRoot: root)
        let today = today
        Task {
            let result = await Task.detached {
                Result {
                    let vault = Vault(root: root, clock: clock)
                    let state = StateStore(vaultRoot: root)
                    return (
                        try vault.allTasks(), try state.replyChecks(), try state.todayOrder(), try state.nextSteps(),
                        try vault.workLogTotals(on: today, location: location)
                    )
                }
            }.value
            loading = false
            switch result {
            case .success(let (tasks, checks, order, nextSteps, totals)):
                self.tasks = tasks
                self.checks = checks
                self.order = order
                self.nextSteps = nextSteps
                workLogTotals = totals
                nextStepDraft = currentNextStep ?? ""
                meetingTitleDraft = mode.state.meetingTitle ?? ""
                selection = min(selection, max(selectable.count - 1, 0))
                message = nil
            case .failure(let error):
                message = "読み込めませんでした（\(error)）"
            }
        }
    }

    /// パネルを開き直したら、完了にしたタスクは一覧から消す。
    func clearDone() {
        doneKeys = []
    }

    /// 選んでいるタスクを完了にする。完了にしたものなら未完了に戻す。
    /// 計測中のタスクを完了にしたときは、タイマーも止めて記録する。
    func toggleDoneSelected() {
        guard let target = selected, let root = settings.vaultURL else { return }
        let wasDone = isDone(target)
        let clock = clock
        Task {
            let result = await Task.detached { Result { try Vault(root: root, clock: clock).setDone(target, !wasDone) } }.value
            switch result {
            case .success(let item):
                if let key = Self.doneKey(path: target.path, taskID: item.taskID) {
                    if wasDone { doneKeys.remove(key) } else { doneKeys.insert(key) }
                }
                if !wasDone, let session = timer.session, session.path == target.path, session.taskID == item.taskID {
                    timer.stop()
                }
                reload()
            case .failure(VaultError.lineChanged):
                // 読んだあとにファイルが変わっていた（他のアプリでの編集や、計測を始めてIDが付いたなど）
                message = "ファイルが変わっていたので読み直しました。もう一度押してください"
                reload()
            case .failure(let error):
                message = wasDone ? "未完了に戻せませんでした（\(error)）" : "完了にできませんでした（\(error)）"
            }
        }
    }

    // MARK: - 返信確認

    struct CheckAction {
        var title: String
        var prominent = false
        var enabled = true
        var perform: () -> Void
    }

    /// 浮上した確認のボタン（一覧で選んでいるときは、並び順の数字キーでも押せる）。
    /// 相手の番（#待ち）と自分の番（#返信）で並びが変わる。
    func actions(for check: DueCheck) -> [CheckAction] {
        let open = CheckAction(title: "開く", prominent: check.suggestsReminder, enabled: check.chatLink != nil) { [weak self] in
            self?.openCheck(check)
        }
        if check.isMyTurn {
            return [
                CheckAction(title: "返信した・完了") { [weak self] in self?.completeCheck(check) },
                CheckAction(title: "返信した・待つ") { [weak self] in self?.sentCheck(check) },
                CheckAction(title: "あとで") { [weak self] in self?.postponeCheck(check) },
                open,
            ]
        }
        return [
            CheckAction(title: "返信あり・完了") { [weak self] in self?.completeCheck(check) },
            CheckAction(title: "返信あり・こちらから返信") { [weak self] in self?.replyBackCheck(check) },
            CheckAction(title: "返信あり・作業が発生") { [weak self] in self?.followUpCheck(check) },
            CheckAction(title: "まだ") { [weak self] in self?.postponeCheck(check) },
            open,
        ]
    }

    /// 返信あり・完了（自分の番なら、返信した・完了）。
    func completeCheck(_ check: DueCheck) {
        runCheckAction("完了にできませんでした") { try $0.complete(check.task) }
    }

    /// まだ（自分の番なら、あとで）：次の正時へ送る。
    func postponeCheck(_ check: DueCheck) {
        runCheckAction("次の枠へ送れませんでした") { try $0.postpone(check.task) }
    }

    /// 返信あり・こちらから返信：#返信 に付け替え、自分の番にする。
    func replyBackCheck(_ check: DueCheck) {
        runCheckAction("自分の番にできませんでした") { try $0.replyBack(check.task) }
    }

    /// 返信した・待つ：#待ち に付け替え、次の確認枠へ送る。
    func sentCheck(_ check: DueCheck) {
        runCheckAction("相手の番にできませんでした") { try $0.sent(check.task) }
    }

    /// 返信あり・作業が発生：受け箱パネルで新しいタスクを書いてもらい、保存したら元の確認を終える。
    func followUpCheck(_ check: DueCheck) {
        onFollowUp?(check)
    }

    /// 開く：チャットのリンクを開く。
    func openCheck(_ check: DueCheck) {
        guard let url = check.chatLink.flatMap({ URL(string: $0.url) }) else {
            message = "開くリンクがありません"
            return
        }
        NSWorkspace.shared.open(url)
    }

    /// 返信あり・作業が発生で保存したあと、元の確認を終える。
    func finishFollowUp(_ task: LocatedTask) {
        runCheckAction("元の返信確認を終えられませんでした") { try $0.complete(task) }
    }

    private func runCheckAction(_ failure: String, _ action: @escaping @Sendable (ReplyChecks) throws -> Void) {
        guard let root = settings.vaultURL else { return }
        let service = ReplyChecks(vaultRoot: root, schedule: settings.checkSlots, clock: clock)
        Task {
            let result = await Task.detached { Result { try action(service) } }.value
            switch result {
            case .success:
                reload()
            case .failure(VaultError.lineChanged):
                message = "ファイルが変わっていたので読み直しました。もう一度押してください"
                reload()
            case .failure(let error):
                message = "\(failure)（\(error)）"
            }
        }
    }

    func moveSelection(by offset: Int) {
        selection = min(max(selection + offset, 0), max(selectable.count - 1, 0))
    }

    /// 選んでいる「今日」のタスクを動かし、並び順を保存する。ブロックIDのないものには先にIDを付ける。
    func moveSelectedToday(by offset: Int) {
        guard mode.mode == .normal, let target = selected,
              todayShown.contains(where: { $0.path == target.path && $0.line == target.line }),
              let root = settings.vaultURL
        else { return }
        let all = todayAll
        let clock = clock
        Task {
            let result = await Task.detached {
                Result {
                    let vault = Vault(root: root, clock: clock)
                    var ids: [String] = []
                    var targetID = target.task.taskID
                    for located in all {
                        let id = try located.task.taskID ?? vault.assignID(to: located)
                        if located.path == target.path, located.line == target.line { targetID = id }
                        ids.append(id)
                    }
                    let order = DisplayRules.move(targetID!, by: offset, in: ids)
                    try StateStore(vaultRoot: root).setTodayOrder(order)
                    return order
                }
            }.value
            switch result {
            case .success:
                selection = min(max(selection + offset, dueChecks.count), dueChecks.count + todayShown.count - 1)
                reload()
            case .failure(let error):
                message = "並べ替えられませんでした（\(error)）"
            }
        }
    }

    /// 会議の名前を保存する。
    func saveMeetingTitle() {
        mode.setMeetingTitle(meetingTitleDraft)
    }

    /// 計測中のタスクの「次の1手」を保存する。
    func saveNextStep() {
        guard let root = settings.vaultURL, let session = timer.session else { return }
        let text = nextStepDraft
        Task {
            let result = await Task.detached {
                Result { try StateStore(vaultRoot: root).setNextStep(text, taskID: session.taskID) }
            }.value
            switch result {
            case .success:
                reload()
            case .failure(let error):
                message = "保存できませんでした（\(error)）"
            }
        }
    }
}
