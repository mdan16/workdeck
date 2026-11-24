import Foundation

/// 会議モードの記録。入るときに作業のタイマーを止め、抜けるときに `## 作業時間` へ `#会議` 付きで書く。
public struct MeetingLog: Sendable {
    private let vault: Vault
    private let timer: WorkTimer
    private let clock: any WorkdeckClock

    public init(vaultRoot: URL, clock: any WorkdeckClock = SystemClock(), calendar: Calendar = .current) {
        vault = Vault(root: vaultRoot, clock: clock, calendar: calendar)
        timer = WorkTimer(vaultRoot: vaultRoot, clock: clock, calendar: calendar)
        self.clock = clock
    }

    /// 会議モードに入る。計測中のタイマーは止めて記録する（止めた記録を返す）。
    ///
    /// 今日のデイリーノートがなければ入らない（タイマーと同じく、こちらでノートを作らないため）。
    @discardableResult
    public func start() throws -> RecordOutcome? {
        let path = DailyNoteLocation.load(vaultRoot: vault.root).path(for: vault.today)
        guard try vault.fileExists(path) else { throw WorkTimerError.dailyNoteMissing(path: path) }
        return try timer.stop()
    }

    /// 会議モードを抜けたときに記録する。1分未満なら記録せず nil。
    @discardableResult
    public func finish(_ state: ModeState) throws -> MeetingLogEntry? {
        let now = clock.now()
        guard state.mode == .meeting, now.timeIntervalSince(state.since) >= WorkLogEntry.minimumDuration else { return nil }
        let entry = MeetingLogEntry(start: state.since, end: now, title: state.meetingTitle, note: state.meetingNote)
        try vault.appendMeetingLog(entry, location: DailyNoteLocation.load(vaultRoot: vault.root))
        return entry
    }
}
