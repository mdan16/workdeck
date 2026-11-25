import Foundation

/// 浮上した返信確認を1件ずつ処理する。
public struct ReplyChecks: Sendable {
    private let vault: Vault
    private let state: StateStore
    private let workHours: WorkHours
    private let clock: any WorkdeckClock
    private let calendar: Calendar

    public init(
        vaultRoot: URL,
        workHours: WorkHours = .standard,
        clock: any WorkdeckClock = SystemClock(),
        calendar: Calendar = .current,
        idGenerator: TaskIDGenerator = TaskIDGenerator()
    ) {
        vault = Vault(root: vaultRoot, clock: clock, calendar: calendar, idGenerator: idGenerator)
        state = StateStore(vaultRoot: vaultRoot, timeZone: calendar.timeZone)
        self.workHours = workHours
        self.clock = clock
        self.calendar = calendar
    }

    /// 返信あり・完了：タスクを完了にして、返信確認を終える。
    /// 「返信あり・作業が発生」で新しいタスクを受け箱に入れたあとも、これで元のタスクを終える。
    public func complete(_ task: LocatedTask) throws {
        let item = try vault.setDone(task, true)
        if let id = item.taskID {
            try state.removeCheck(taskID: id)
        }
    }

    /// まだ：1時間後（次の正時）へ送る。終業を過ぎるなら翌日の始業。送った先の時刻を返す。
    @discardableResult
    public func postpone(_ task: LocatedTask) throws -> Date {
        guard let id = task.task.taskID else { throw VaultError.taskNotFound(taskID: "", path: task.path) }
        let due = workHours.nextHour(after: clock.now(), calendar: calendar)
        try state.postponeCheck(taskID: id, to: due)
        return due
    }

    /// 返信あり・作業が発生：受け箱に入れる新しいタスクの入力欄（タイトルとリンクを引き継ぐ）。
    public static func followUpForm(for task: LocatedTask) -> InboxForm {
        InboxForm(title: task.task.title, link: task.task.links.first)
    }
}
