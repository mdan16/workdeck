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
    private(set) var workLogTotal: TimeInterval = 0
    private(set) var loading = false
    private(set) var message: String?
    /// 選べるタスク（`selectable`）の中で選んでいる位置。
    var selection = 0
    var nextStepDraft = ""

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

    /// 会議・締めの一覧に出す最大件数（区画ごと）。
    static let listLimit = 8

    var today: TaskDate {
        TaskDate(date: clock.now(), calendar: .current)
    }

    // MARK: - 区画

    var dueChecks: [DueCheck] {
        DisplayRules.dueChecks(tasks, checks: checks, now: clock.now())
    }

    var todayAll: [LocatedTask] {
        DisplayRules.today(tasks, today: today, order: order)
    }

    /// 一覧にいるあいだは「今日」をすべて出す（隠れていたタスクも並べ替えられるようにするため）。
    var showsAllToday = false

    /// 表示する「今日」。ふだんは最大5件。
    var todayShown: [LocatedTask] {
        showsAllToday ? todayAll : Array(todayAll.prefix(DisplayRules.todayLimit))
    }

    var waiting: [LocatedTask] { DisplayRules.waiting(tasks) }
    var inbox: [LocatedTask] { DisplayRules.inbox(tasks) }
    var tomorrow: [LocatedTask] { DisplayRules.tomorrow(tasks, today: today) }
    var meetingTasks: [LocatedTask] { DisplayRules.meeting(tasks, participants: mode.participants) }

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
        case .focus: []
        case .meeting: Array(meetingTasks.prefix(Self.listLimit))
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
                        try vault.workLogTotal(on: today, location: location)
                    )
                }
            }.value
            loading = false
            switch result {
            case .success(let (tasks, checks, order, nextSteps, total)):
                self.tasks = tasks
                self.checks = checks
                self.order = order
                self.nextSteps = nextSteps
                workLogTotal = total
                nextStepDraft = currentNextStep ?? ""
                selection = min(selection, max(selectable.count - 1, 0))
                message = nil
            case .failure(let error):
                message = "読み込めませんでした（\(error)）"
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
