import Foundation
import Observation
import WorkdeckCore

/// 1日の計画の画面の中身。変えるたびに、今日のデイリーノートの `## 予定` を書き直す。
@MainActor
@Observable
final class PlanModel {
    /// タイムラインの1行。
    enum Row: Identifiable {
        case entry(ScheduleEntry)
        case free(TimeRange)

        var id: String {
            switch self {
            case .entry(let entry): "e\(entry.range.start.minutes)-\(entry.range.end.minutes)-\(entry.title)"
            case .free(let range): "f\(range.start.minutes)-\(range.end.minutes)"
            }
        }

        var range: TimeRange {
            switch self {
            case .entry(let entry): entry.range
            case .free(let range): range
            }
        }
    }

    private(set) var plan = DayPlan()
    private(set) var tasks: [LocatedTask] = []
    private(set) var order: [String] = []
    private(set) var estimates: [String: Int] = [:]
    /// 今日のデイリーノートがあるか。なければ編集できない。
    private(set) var hasDailyNote = true
    private(set) var dailyNotePath = ""
    private(set) var message: String?
    /// エラーではない知らせ（組み直しで外したブロックなど）。
    var notice: String?
    /// クリックで配置するために選んでいるタスク。
    var selectedTaskKey: String?

    // 会議の追加
    var meetingTitle = ""
    var meetingStart = 10 * 60
    var meetingEnd = 10 * 60 + 30

    private let settings: AppSettings
    private let clock: any WorkdeckClock

    init(settings: AppSettings, clock: any WorkdeckClock) {
        self.settings = settings
        self.clock = clock
    }

    var today: TaskDate {
        TaskDate(date: clock.now(), calendar: .current)
    }

    /// 動かせない予定（確認枠と昼休み）。1日の時間帯にかかるものだけ。
    var routine: [ScheduleEntry] {
        DayPlan.routine(checkSlots: settings.checkSlots, lunch: settings.lunch).filter { $0.range.overlaps(day) }
    }

    var day: TimeRange { settings.day }

    var todayTasks: [LocatedTask] {
        DisplayRules.today(tasks, today: today, order: order)
    }

    var thisWeek: [LocatedTask] {
        DisplayRules.thisWeek(tasks)
    }

    var capacity: DayCapacity {
        DayCapacity(plan: plan, day: day, routine: routine, today: todayTasks, estimates: estimates)
    }

    /// タイムライン：予定と空き時間を時刻順に。1日の時間帯の外の予定も出す。
    var rows: [Row] {
        let entries = plan.entries(routine: routine).map(Row.entry)
        let free = plan.freeRanges(day: day, routine: routine).map(Row.free)
        return (entries + free).sorted { ($0.range.start, $0.range.end) < ($1.range.start, $1.range.end) }
    }

    /// 15分ごとの時刻の選択肢（1日の時間帯の中）。
    var quarterHours: [Int] {
        Array(stride(from: day.start.minutes, through: day.end.minutes, by: 15))
    }

    static func key(_ task: LocatedTask) -> String {
        "\(task.path)#\(task.line)"
    }

    func task(forKey key: String) -> LocatedTask? {
        tasks.first { Self.key($0) == key }
    }

    func estimate(for task: LocatedTask) -> Int? {
        task.task.taskID.flatMap { estimates[$0] }
    }

    /// 集中ブロックに入っている時刻（タスクの一覧に出す）。
    func placedTime(for task: LocatedTask) -> ClockTime? {
        guard let id = task.task.taskID else { return nil }
        return plan.blocks.first { if case .focus(let blockID, _, _) = $0.kind { blockID == id } else { false } }?.range.start
    }

    // MARK: - 読む

    func reload() {
        guard let root = settings.vaultURL else {
            message = "Vaultのフォルダが未設定です"
            return
        }
        let clock = clock
        let today = today
        let location = DailyNoteLocation.load(vaultRoot: root)
        dailyNotePath = location.path(for: today)
        Task {
            let result = await Task.detached {
                Result {
                    let vault = Vault(root: root, clock: clock)
                    let state = StateStore(vaultRoot: root)
                    return (try vault.allTasks(), try state.todayOrder(), try state.estimates(),
                            try vault.dayPlan(on: today, location: location))
                }
            }.value
            switch result {
            case .success(let (tasks, order, estimates, plan)):
                self.tasks = tasks
                self.order = order
                self.estimates = estimates
                self.plan = plan ?? DayPlan()
                hasDailyNote = plan != nil
                message = nil
            case .failure(let error):
                message = "読み込めませんでした（\(error)）"
            }
        }
    }

    // MARK: - 変える

    /// タスクを空き時間に入れる。長さは見積もり（なければ30分）。ID のないタスクには先に ID を付ける。
    func place(taskKey: String, in gap: TimeRange) {
        guard let task = task(forKey: taskKey), let root = settings.vaultURL else { return }
        let minutes = estimate(for: task) ?? DisplayRules.estimateChoices[0]
        let clock = clock
        Task {
            let result = await Task.detached {
                Result { try task.task.taskID ?? Vault(root: root, clock: clock).assignID(to: task) }
            }.value
            switch result {
            case .success(let id):
                var next = plan
                next.place(task, taskID: id, minutes: minutes, in: gap)
                selectedTaskKey = nil
                save(next, reloadAfter: task.task.taskID == nil)
            case .failure(let error):
                message = "入れられませんでした（\(error)）"
            }
        }
    }

    /// 組み直す：まだ終わっていない集中ブロックを、今から順番に空き時間へ入れ直す。
    func reschedule() {
        let (next, overflow) = plan.rescheduled(
            from: ClockTime(date: clock.now(), calendar: .current), day: day, routine: routine)
        save(next)
        if !overflow.isEmpty {
            notice = "入りきらないブロックを外しました：\(overflow.map(\.title).joined(separator: "、"))（締めで決めます）"
        }
    }

    func remove(_ entry: ScheduleEntry) {
        var next = plan
        next.remove(entry)
        save(next)
    }

    func addMeeting() {
        let title = meetingTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else {
            message = "会議の名前を入れてください"
            return
        }
        guard meetingEnd > meetingStart else {
            message = "会議の終わりは始まりより後にしてください"
            return
        }
        var next = plan
        next.meetings.append(ScheduleEntry(
            range: TimeRange(start: ClockTime(minutes: meetingStart), end: ClockTime(minutes: meetingEnd)),
            kind: .meeting(title)))
        meetingTitle = ""
        save(next)
    }

    func setEstimate(_ minutes: Int, for task: LocatedTask) {
        guard let root = settings.vaultURL else { return }
        let clock = clock
        Task {
            let result = await Task.detached {
                Result {
                    let id = try task.task.taskID ?? Vault(root: root, clock: clock).assignID(to: task)
                    try StateStore(vaultRoot: root).setEstimate(minutes, taskID: id)
                    return id
                }
            }.value
            switch result {
            case .success(let id):
                estimates[id] = minutes
                if task.task.taskID == nil { reload() }
            case .failure(let error):
                message = "見積もりを保存できませんでした（\(error)）"
            }
        }
    }

    /// 今週の候補を今日やることにする。
    func adopt(_ task: LocatedTask) {
        guard let root = settings.vaultURL else { return }
        let clock = clock
        let today = today
        Task {
            let result = await Task.detached { Result { try Vault(root: root, clock: clock).adoptThisWeek(task, on: today) } }.value
            switch result {
            case .success:
                reload()
            case .failure(let error):
                message = "今日にできませんでした（\(error)）"
            }
        }
    }

    private func save(_ next: DayPlan, reloadAfter: Bool = false) {
        guard let root = settings.vaultURL else { return }
        let routine = routine
        let today = today
        let location = DailyNoteLocation.load(vaultRoot: root)
        plan = next
        Task {
            let result = await Task.detached {
                Result { try Vault(root: root).saveDayPlan(next, routine: routine, on: today, location: location) }
            }.value
            switch result {
            case .success:
                message = nil
                if reloadAfter { reload() }
            case .failure(DayPlanError.dailyNoteMissing(let path)):
                hasDailyNote = false
                message = "今日のデイリーノート（\(path)）がありません。Obsidianで作ってから計画してください"
            case .failure(VaultError.lineChanged):
                message = "ファイルが変わっていたので読み直しました。もう一度操作してください"
                reload()
            case .failure(let error):
                message = "保存できませんでした（\(error)）"
            }
        }
    }
}
