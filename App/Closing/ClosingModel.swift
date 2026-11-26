import AppKit
import Observation
import WorkdeckCore

/// 終業前の締めの中身：受け箱の仕分け → 残った「今日」の行き先 → 作業時間の確認 → 明日の計画。
@MainActor
@Observable
final class ClosingModel {
    /// 受け箱のタスクの行き先。
    enum InboxAction {
        case today, tomorrow, done, delete
    }

    /// 残った「今日」のタスクの行き先（黙って持ち越さない）。
    enum TodayAction {
        case tomorrow, thisWeek, backlog
    }

    private(set) var tasks: [LocatedTask] = []
    private(set) var order: [String] = []
    private(set) var totals = WorkLogTotals()
    private(set) var message: String?
    /// ノートへ移すために選んでいる受け箱のタスク。
    private(set) var moving: LocatedTask?

    private let settings: AppSettings
    private let clock: any WorkdeckClock
    /// 移す先のノートを選ぶパネルを開く。
    @ObservationIgnored var chooseDestination: (() -> Void)?

    init(settings: AppSettings, clock: any WorkdeckClock) {
        self.settings = settings
        self.clock = clock
    }

    var today: TaskDate {
        TaskDate(date: clock.now(), calendar: .current)
    }

    var tomorrowDate: TaskDate {
        today.adding(days: 1)
    }

    var inbox: [LocatedTask] { DisplayRules.inbox(tasks) }
    var remainingToday: [LocatedTask] { DisplayRules.today(tasks, today: today, order: order) }
    var tomorrow: [LocatedTask] { DisplayRules.tomorrow(tasks, today: today) }
    var thisWeek: [LocatedTask] { DisplayRules.thisWeek(tasks) }

    // MARK: - 読む

    func reload() {
        guard let root = settings.vaultURL else {
            message = "Vaultのフォルダが未設定です"
            return
        }
        let clock = clock
        let today = today
        let location = DailyNoteLocation.load(vaultRoot: root)
        Task {
            let result = await Task.detached {
                Result {
                    let vault = Vault(root: root, clock: clock)
                    return (try vault.allTasks(), try StateStore(vaultRoot: root).todayOrder(),
                            try vault.workLogTotals(on: today, location: location))
                }
            }.value
            switch result {
            case .success(let (tasks, order, totals)):
                self.tasks = tasks
                self.order = order
                self.totals = totals
                message = nil
            case .failure(let error):
                message = "読み込めませんでした（\(error)）"
            }
        }
    }

    // MARK: - 受け箱の仕分け

    func sort(_ task: LocatedTask, _ action: InboxAction) {
        let today = today
        let tomorrow = tomorrowDate
        run("仕分けできませんでした") { vault in
            switch action {
            case .today: try vault.reschedule(task, to: today)
            case .tomorrow: try vault.reschedule(task, to: tomorrow)
            case .done: try vault.setDone(task, true)
            case .delete: try vault.delete(task)
            }
        }
    }

    /// ノートへ移す：移す先のノートを選ぶパネルを開く。
    func beginMove(_ task: LocatedTask) {
        moving = task
        chooseDestination?()
    }

    /// 移す先が決まったら移す。
    func move(to path: String) async -> String? {
        guard let task = moving, let root = settings.vaultURL else { return "移すタスクがありません" }
        let clock = clock
        let result = await Task.detached { Result { try Vault(root: root, clock: clock).move(task, to: path) } }.value
        moving = nil
        reload()
        if case .failure(let error) = result {
            return "移せませんでした（\(error)）"
        }
        return nil
    }

    // MARK: - 残った「今日」

    func decide(_ task: LocatedTask, _ action: TodayAction) {
        let tomorrow = tomorrowDate
        run("行き先を決められませんでした") { vault in
            switch action {
            case .tomorrow: try vault.reschedule(task, to: tomorrow)
            case .thisWeek: try vault.sendToThisWeek(task)
            case .backlog: try vault.sendToBacklog(task)
            }
        }
    }

    // MARK: - 明日の計画

    /// 今週の候補を明日やることにする。
    func adoptForTomorrow(_ task: LocatedTask) {
        let tomorrow = tomorrowDate
        run("明日にできませんでした") { try $0.adoptThisWeek(task, on: tomorrow) }
    }

    // MARK: - 作業時間

    /// 今日のデイリーノートを Obsidian で開く。
    func openDailyNote() {
        guard let root = settings.vaultURL else { return }
        let path = DailyNoteLocation.load(vaultRoot: root).path(for: today)
        var components = URLComponents()
        components.scheme = "obsidian"
        components.host = "open"
        components.queryItems = [
            URLQueryItem(name: "vault", value: root.lastPathComponent),
            URLQueryItem(name: "file", value: path),
        ]
        if let url = components.url {
            NSWorkspace.shared.open(url)
        }
    }

    private func run(_ failure: String, _ action: @escaping @Sendable (Vault) throws -> Void) {
        guard let root = settings.vaultURL else { return }
        let clock = clock
        Task {
            let result = await Task.detached { Result { try action(Vault(root: root, clock: clock)) } }.value
            switch result {
            case .success:
                message = nil
            case .failure(VaultError.lineChanged):
                message = "ファイルが変わっていたので読み直しました。もう一度押してください"
            case .failure(let error):
                message = "\(failure)（\(error)）"
            }
            reload()
        }
    }
}
