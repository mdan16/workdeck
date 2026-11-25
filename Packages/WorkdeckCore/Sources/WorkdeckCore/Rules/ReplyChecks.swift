import Foundation

/// 浮上した返信確認を1件ずつ処理する。
public struct ReplyChecks: Sendable {
    private let vault: Vault
    private let state: StateStore
    private let schedule: CheckSlotSchedule
    private let clock: any WorkdeckClock
    private let calendar: Calendar

    public init(
        vaultRoot: URL,
        schedule: CheckSlotSchedule = .standard,
        clock: any WorkdeckClock = SystemClock(),
        calendar: Calendar = .current,
        idGenerator: TaskIDGenerator = TaskIDGenerator()
    ) {
        vault = Vault(root: vaultRoot, clock: clock, calendar: calendar, idGenerator: idGenerator)
        state = StateStore(vaultRoot: vaultRoot, timeZone: calendar.timeZone)
        self.schedule = schedule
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

    /// 返信あり・こちらから返信：`#待ち` を `#返信` に付け替える。確認は出したまま（自分の番として）にする。
    public func replyBack(_ task: LocatedTask) throws {
        let id = try requireID(task)
        try vault.updateTask(taskID: id, in: task.path) { $0.replaceTag(InboxForm.waitingTag, with: InboxForm.replyTag) }
        try state.setCheck(taskID: id, due: clock.now())
    }

    /// 返信した・待つ：`#返信` を `#待ち` に付け替え、次の確認枠で相手の返信を確かめる。送った先の時刻を返す。
    @discardableResult
    public func sent(_ task: LocatedTask) throws -> Date {
        let id = try requireID(task)
        try vault.updateTask(taskID: id, in: task.path) { $0.replaceTag(InboxForm.replyTag, with: InboxForm.waitingTag) }
        let due = schedule.date(for: .next, now: clock.now(), calendar: calendar)
        try state.setCheck(taskID: id, due: due)
        return due
    }

    /// まだ（自分の番なら「あとで」）：次の確認枠へ送る。送った先の時刻を返す。
    @discardableResult
    public func postpone(_ task: LocatedTask) throws -> Date {
        let id = try requireID(task)
        let due = schedule.date(for: .next, now: clock.now(), calendar: calendar)
        try state.postponeCheck(taskID: id, to: due)
        return due
    }

    private func requireID(_ task: LocatedTask) throws -> String {
        guard let id = task.task.taskID else { throw VaultError.taskNotFound(taskID: "", path: task.path) }
        return id
    }

    /// 返信あり・作業が発生：受け箱に入れる新しいタスクの入力欄（タイトルとリンクを引き継ぐ）。
    public static func followUpForm(for task: LocatedTask) -> InboxForm {
        InboxForm(title: task.task.title, link: task.task.links.first)
    }
}
