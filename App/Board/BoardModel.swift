import Foundation
import Observation
import WorkdeckCore

/// パネルの下半分に出す、モードごとのタスク。
@MainActor
@Observable
final class BoardModel {
    private(set) var tasks: [LocatedTask] = []
    private(set) var checks: [String: Date] = [:]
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
    var meetingTitleDraft = ""

    let mode: ModeController
    let timer: TimerController
    let clock: any WorkdeckClock
    private let settings: AppSettings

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
        DisplayRules.dueChecks(shownTasks, checks: checks, now: clock.now())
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
    var inbox: [LocatedTask] { DisplayRules.inbox(shownTasks) }
    var tomorrow: [LocatedTask] { DisplayRules.tomorrow(shownTasks, today: today) }

    /// パネルを開いているあいだに完了にしたか。
    func isDone(_ located: LocatedTask) -> Bool {
        Self.doneKey(path: located.path, blockID: located.task.blockID).map(doneKeys.contains) ?? false
    }

    private static func doneKey(path: String, blockID: String?) -> String? {
        blockID.map { path + "#" + $0 }
    }

    /// 計測中のタスク（今の1件）。
    var current: LocatedTask? {
        guard let session = timer.session else { return nil }
        return tasks.first { $0.path == session.path && $0.task.blockID == session.blockID }
    }

    var currentNextStep: String? {
        timer.session.flatMap { nextSteps[$0.blockID] }
    }

    /// ↑↓で選べるタスク（表示している順）。
    var selectable: [LocatedTask] {
        switch mode.mode {
        case .normal: dueChecks.map(\.task) + todayShown
        case .focus, .meeting: []
        case .closing: [inbox, waiting, tomorrow].flatMap { $0.prefix(Self.listLimit) }
        }
    }

    var selected: LocatedTask? {
        let items = selectable
        return items.indices.contains(selection) ? items[selection] : nil
    }

    func isSelected(_ task: LocatedTask, focused: Bool) -> Bool {
        focused && selected.map { $0.path == task.path && $0.line == task.line } == true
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
                        try vault.allTasks(), try state.checks(), try state.todayOrder(), try state.nextSteps(),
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
                if let key = Self.doneKey(path: target.path, blockID: item.blockID) {
                    if wasDone { doneKeys.remove(key) } else { doneKeys.insert(key) }
                }
                if !wasDone, let session = timer.session, session.path == target.path, session.blockID == item.blockID {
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
                    var targetID = target.task.blockID
                    for located in all {
                        let id = try located.task.blockID ?? vault.assignBlockID(to: located)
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
                Result { try StateStore(vaultRoot: root).setNextStep(text, blockID: session.blockID) }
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
