import Foundation

/// 1つだけのタイマー。計測中の状態は state.json に置き、止めたらデイリーノートに記録する。
public struct WorkTimer: Sendable {
    private let vault: Vault
    private let state: StateStore
    private let clock: any WorkdeckClock

    public init(
        vaultRoot: URL,
        clock: any WorkdeckClock = SystemClock(),
        calendar: Calendar = .current,
        idGenerator: BlockIDGenerator = BlockIDGenerator()
    ) {
        vault = Vault(root: vaultRoot, clock: clock, calendar: calendar, idGenerator: idGenerator)
        state = StateStore(vaultRoot: vaultRoot, timeZone: calendar.timeZone)
        self.clock = clock
    }

    public func current() throws -> TimerSession? {
        try state.timer()
    }

    /// タスクの計測を始める。計測中のタイマーがあれば、止めて記録してから切り替える。
    /// ブロックIDのないタスクには、先にIDを付ける。
    @discardableResult
    public func start(_ task: LocatedTask) throws -> TimerSession {
        let blockID = try task.task.blockID ?? vault.assignBlockID(to: task)
        if let running = try state.timer() {
            if running.blockID == blockID, running.path == task.path {
                return running
            }
            try record(running)
        }
        let session = TimerSession(blockID: blockID, path: task.path, title: task.task.title, startedAt: clock.now())
        try state.setTimer(session)
        return session
    }

    /// 止めて記録する。記録した内容を返す（1分未満なら記録しない）。
    @discardableResult
    public func stop() throws -> WorkLogEntry? {
        guard let running = try state.timer() else { return nil }
        let entry = try record(running)
        try state.setTimer(nil)
        return entry
    }

    @discardableResult
    private func record(_ session: TimerSession) throws -> WorkLogEntry? {
        let now = clock.now()
        guard now.timeIntervalSince(session.startedAt) >= WorkLogEntry.minimumDuration else { return nil }
        let entry = WorkLogEntry(
            start: session.startedAt, end: now, title: session.title, path: session.path, blockID: session.blockID)
        try vault.appendWorkLog(entry, location: DailyNoteLocation.load(vaultRoot: vault.root))
        return entry
    }
}

/// 対応待ちの件数。時刻が来た返信確認のうち、タスクがまだ未完了のもの。
public func dueCheckCount(checks: [String: Date], openBlockIDs: Set<String>, now: Date) -> Int {
    checks.filter { $0.value <= now && openBlockIDs.contains($0.key) }.count
}
