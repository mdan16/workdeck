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
    ///
    /// 今日のデイリーノートがなければ始めない。こちらで作るとテンプレートが使われなくなるため、
    /// Obsidian で作ってもらう。このとき計測中のタイマーはそのまま続く。
    ///
    /// 会議モードの間は始めない（作業と会議の時間が重ならないようにするため）。
    @discardableResult
    public func start(_ task: LocatedTask) throws -> TimerStart {
        guard try state.mode()?.mode != .meeting else { throw WorkTimerError.inMeeting }
        let path = todayNotePath()
        guard try vault.fileExists(path) else { throw WorkTimerError.dailyNoteMissing(path: path) }

        let blockID = try task.task.blockID ?? vault.assignBlockID(to: task)
        var previous: RecordOutcome?
        if let running = try state.timer() {
            if running.blockID == blockID, running.path == task.path {
                return TimerStart(session: running, previous: nil)
            }
            previous = try record(running)
        }
        let session = TimerSession(blockID: blockID, path: task.path, title: task.task.title, startedAt: clock.now())
        try state.setTimer(session)
        return TimerStart(session: session, previous: previous)
    }

    /// 止めて記録する（1分未満なら記録しない）。計測中でなければ nil。
    @discardableResult
    public func stop() throws -> RecordOutcome? {
        guard let running = try state.timer() else { return nil }
        let outcome = try record(running)
        try state.setTimer(nil)
        return outcome
    }

    private func record(_ session: TimerSession) throws -> RecordOutcome {
        let now = clock.now()
        guard now.timeIntervalSince(session.startedAt) >= WorkLogEntry.minimumDuration else { return .tooShort }
        let entry = WorkLogEntry(
            start: session.startedAt, end: now, title: session.title, path: session.path, blockID: session.blockID)
        try vault.appendWorkLog(entry, location: DailyNoteLocation.load(vaultRoot: vault.root))
        return .recorded(entry)
    }

    private func todayNotePath() -> String {
        DailyNoteLocation.load(vaultRoot: vault.root).path(for: vault.today)
    }
}

public enum WorkTimerError: Error, Equatable, Sendable {
    case dailyNoteMissing(path: String)
    /// 会議モードの間は計測を始めない。
    case inMeeting
}

/// 止めたときに記録したかどうか。
public enum RecordOutcome: Equatable, Sendable {
    case recorded(WorkLogEntry)
    /// 1分未満のため記録しなかった。
    case tooShort
}

public struct TimerStart: Equatable, Sendable {
    public var session: TimerSession
    /// 切り替える前に計測していたタスクの記録。切り替えでなければ nil。
    public var previous: RecordOutcome?
}

/// 対応待ちの件数。時刻が来た返信確認のうち、タスクがまだ未完了のもの。
public func dueCheckCount(checks: [String: Date], openBlockIDs: Set<String>, now: Date) -> Int {
    checks.filter { $0.value <= now && openBlockIDs.contains($0.key) }.count
}
