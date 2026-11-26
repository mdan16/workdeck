import Foundation

/// 1日の中の時刻（分）。日付は持たない。
public struct ClockTime: Hashable, Comparable, Sendable {
    /// 0時からの分。
    public let minutes: Int

    public init(minutes: Int) {
        self.minutes = min(max(minutes, 0), 24 * 60)
    }

    public init(hour: Int, minute: Int = 0) {
        self.init(minutes: hour * 60 + minute)
    }

    /// `9:30` `09:30` を読む。
    public init?<S: StringProtocol>(_ text: S) {
        let pieces = text.split(separator: ":")
        guard pieces.count == 2, let h = Int(pieces[0]), let m = Int(pieces[1]),
              (0..<24).contains(h), (0..<60).contains(m)
        else { return nil }
        self.init(hour: h, minute: m)
    }

    public init(date: Date, calendar: Calendar) {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        self.init(hour: c.hour!, minute: c.minute!)
    }

    /// `09:30`（`## 予定` に書く形）。
    public var label: String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    public static func < (lhs: ClockTime, rhs: ClockTime) -> Bool {
        lhs.minutes < rhs.minutes
    }
}

/// 時刻の範囲（終わりは含まない）。
public struct TimeRange: Hashable, Sendable {
    public var start: ClockTime
    public var end: ClockTime

    public init(start: ClockTime, end: ClockTime) {
        self.start = start
        self.end = max(start, end)
    }

    public var minutes: Int {
        end.minutes - start.minutes
    }

    public func overlaps(_ other: TimeRange) -> Bool {
        start < other.end && other.start < end
    }
}

/// `## 予定` の1行。
public struct ScheduleEntry: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case checkSlot
        case lunch
        case meeting(String)
        /// 集中ブロック（タスクを ID で指す）。
        case focus(taskID: String, path: String, title: String)
    }

    public var range: TimeRange
    public var kind: Kind

    public init(range: TimeRange, kind: Kind) {
        self.range = range
        self.kind = kind
    }

    /// 動かせない予定（確認枠・昼休み・会議）か。
    public var isFixed: Bool {
        if case .focus = kind { return false }
        return true
    }

    public var title: String {
        switch kind {
        case .checkSlot: "確認枠"
        case .lunch: "昼休み"
        case .meeting(let name): name
        case .focus(_, _, let title): title
        }
    }

    /// `- 10:00 - 11:30 集中 [[Projects/demo|タイトル]] (id)` などの形。
    public var line: String {
        let head = "- \(range.start.label) - \(range.end.label) "
        switch kind {
        case .checkSlot:
            return head + "確認枠"
        case .lunch:
            return head + "昼休み"
        case .meeting(let name):
            return head + "会議 " + name
        case .focus(let id, let path, let title):
            let entry = WorkLogEntry(start: .distantPast, end: .distantPast, title: title, path: path, taskID: id)
            return head + "集中 " + entry.link
        }
    }

    /// `## 予定` の1行を読む。チェックボックス付き（`- [ ] 10:00 - …`）も読む。知らない形なら nil。
    public static func parse(_ line: String) -> ScheduleEntry? {
        var rest = Substring(line.trimmingWhitespace)
        guard rest.hasPrefix("- ") else { return nil }
        rest = rest.dropFirst(2)
        if rest.hasPrefix("["), rest.count >= 4, rest[rest.index(rest.startIndex, offsetBy: 2)] == "]" {
            rest = rest.dropFirst(3).drop { $0 == " " }
        }
        let parts = rest.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
        guard parts.count == 4, parts[1] == "-", let start = ClockTime(parts[0]), let end = ClockTime(parts[2]) else {
            return nil
        }
        let range = TimeRange(start: start, end: end)
        let body = String(parts[3]).trimmingWhitespace
        if body == "確認枠" { return ScheduleEntry(range: range, kind: .checkSlot) }
        if body == "昼休み" { return ScheduleEntry(range: range, kind: .lunch) }
        if body.hasPrefix("会議 ") {
            return ScheduleEntry(range: range, kind: .meeting(String(body.dropFirst(3)).trimmingWhitespace))
        }
        if body.hasPrefix("集中 "), let link = WorkLogEntry.parseLink(String(body.dropFirst(3))) {
            return ScheduleEntry(range: range, kind: .focus(taskID: link.taskID, path: link.path, title: link.title))
        }
        return nil
    }
}

/// 1日の計画。会議と集中ブロックは `## 予定` に書いて持ち、確認枠と昼休みは設定から作る。
public struct DayPlan: Equatable, Sendable {
    public static let heading = "## 予定"
    /// 確認枠のブロックの長さ。
    public static let checkSlotMinutes = 15

    public var meetings: [ScheduleEntry] = []
    public var blocks: [ScheduleEntry] = []

    public init(meetings: [ScheduleEntry] = [], blocks: [ScheduleEntry] = []) {
        self.meetings = meetings
        self.blocks = blocks
    }

    /// `## 予定` の行から読む。確認枠と昼休みの行は設定から作り直すので読み捨てる。
    public init(entries: [ScheduleEntry]) {
        for entry in entries {
            switch entry.kind {
            case .meeting: meetings.append(entry)
            case .focus: blocks.append(entry)
            case .checkSlot, .lunch: break
            }
        }
    }

    /// 設定から作る動かせない予定（確認枠と昼休み）。
    public static func routine(checkSlots: CheckSlotSchedule, lunch: TimeRange?) -> [ScheduleEntry] {
        var entries = checkSlots.times.map { time in
            let start = ClockTime(hour: time.hour, minute: time.minute)
            return ScheduleEntry(
                range: TimeRange(start: start, end: ClockTime(minutes: start.minutes + checkSlotMinutes)), kind: .checkSlot)
        }
        if let lunch, lunch.minutes > 0 {
            entries.append(ScheduleEntry(range: lunch, kind: .lunch))
        }
        return entries
    }

    /// 時刻順に並べたすべての予定。
    public func entries(routine: [ScheduleEntry]) -> [ScheduleEntry] {
        (routine + meetings + blocks).sorted { ($0.range.start, $0.range.end) < ($1.range.start, $1.range.end) }
    }

    /// 1日の時間帯のうち、予定が入っていない時間。`includingBlocks` が false なら、集中ブロックも空きとして数える。
    public func freeRanges(day: TimeRange, routine: [ScheduleEntry], includingBlocks: Bool = true) -> [TimeRange] {
        let busy = (routine + meetings + (includingBlocks ? blocks : [])).map(\.range).sorted { $0.start < $1.start }
        var free: [TimeRange] = []
        var cursor = day.start
        for range in busy where range.end > cursor && range.start < day.end {
            if range.start > cursor {
                free.append(TimeRange(start: cursor, end: min(range.start, day.end)))
            }
            cursor = max(cursor, range.end)
        }
        if cursor < day.end {
            free.append(TimeRange(start: cursor, end: day.end))
        }
        return free
    }

    /// タスクを空き時間の先頭に集中ブロックとして入れる。長さは見積もり（空き時間に収まらなければ空き時間まで）。
    public mutating func place(_ task: LocatedTask, taskID: String, minutes: Int, in gap: TimeRange) {
        let end = ClockTime(minutes: min(gap.start.minutes + minutes, gap.end.minutes))
        blocks.append(ScheduleEntry(
            range: TimeRange(start: gap.start, end: end),
            kind: .focus(taskID: taskID, path: task.path, title: task.task.title)))
    }

    /// 予定（会議か集中ブロック）を外す。
    public mutating func remove(_ entry: ScheduleEntry) {
        meetings.removeAll { $0 == entry }
        blocks.removeAll { $0 == entry }
    }

    /// 組み直す：まだ終わっていない集中ブロックを、`now`（5分単位に切り上げ）から順番と長さを保って空き時間に入れ直す。
    /// 1つのブロックは分けずに、収まる最初の空き時間に入れる。1日の時間帯に入りきらないブロックは外して返す。
    public func rescheduled(from now: ClockTime, day: TimeRange, routine: [ScheduleEntry]) -> (plan: DayPlan, overflow: [ScheduleEntry]) {
        let start = ClockTime(minutes: (now.minutes + 4) / 5 * 5)
        let done = blocks.filter { $0.range.end <= now }
        let remaining = blocks.filter { $0.range.end > now }.sorted { $0.range.start < $1.range.start }

        var next = DayPlan(meetings: meetings, blocks: done)
        var overflow: [ScheduleEntry] = []
        var cursor = start
        for block in remaining {
            let free = next.freeRanges(day: day, routine: routine)
            let gap = free.first { gap in
                let begin = max(gap.start, cursor)
                return gap.end.minutes - begin.minutes >= block.range.minutes
            }
            guard let gap else {
                overflow.append(block)
                continue
            }
            let begin = max(gap.start, cursor)
            var moved = block
            moved.range = TimeRange(start: begin, end: ClockTime(minutes: begin.minutes + block.range.minutes))
            next.blocks.append(moved)
            cursor = moved.range.end
        }
        return (next, overflow)
    }

    /// `now` に始まる予定（声をかけるため）。始まりから `window` 分のあいだに入っているもの。
    public func starting(at now: ClockTime, within window: Int = 2) -> [ScheduleEntry] {
        (meetings + blocks).filter { $0.range.start <= now && now.minutes < $0.range.start.minutes + window }
    }

    /// `## 予定` に書く行（時刻順）。
    public func lines(routine: [ScheduleEntry]) -> [String] {
        entries(routine: routine).map(\.line)
    }
}

/// 「今日」が入りきるかの確認。
public struct DayCapacity: Equatable, Sendable {
    /// 集中ブロックに使える時間（1日の時間帯から、確認枠・昼休み・会議を除いたもの）。
    public var availableMinutes: Int
    /// 「今日」のタスクの見積もりの合計。
    public var estimatedMinutes: Int
    /// 見積もりのない「今日」のタスクの数。
    public var unestimatedCount: Int
    public var todayCount: Int

    public init(plan: DayPlan, day: TimeRange, routine: [ScheduleEntry], today: [LocatedTask], estimates: [String: Int]) {
        availableMinutes = plan.freeRanges(day: day, routine: routine, includingBlocks: false).map(\.minutes).reduce(0, +)
        let known = today.compactMap { $0.task.taskID.flatMap { estimates[$0] } }
        estimatedMinutes = known.reduce(0, +)
        unestimatedCount = today.count - known.count
        todayCount = today.count
    }

    /// 見積もりの合計が空き時間を超えているか。
    public var isOverAvailable: Bool {
        estimatedMinutes > availableMinutes
    }

    /// 「今日」が上限（5件）を超えているか。
    public var isOverLimit: Bool {
        todayCount > DisplayRules.todayLimit
    }
}
