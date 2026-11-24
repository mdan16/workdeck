import Foundation

/// 受け箱パネルの入力を保存する。行は Inbox.md に、確認枠は state.json に書く。
public struct InboxSaver: Sendable {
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

    @discardableResult
    public func save(_ form: InboxForm) throws -> TaskItem {
        let task = try vault.appendToInbox(form.makeTask(today: vault.today))
        if form.kind == .awaitingReply, let id = task.taskID {
            let due = schedule.date(for: form.slot, now: clock.now(), calendar: calendar)
            try state.setCheck(taskID: id, due: due)
        }
        return task
    }
}
