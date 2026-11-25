import Foundation

/// 返信確認を登録するときの選び方：次の確認枠、今日の時刻（1時間ごと）、明日の朝。
public enum CheckSlotChoice: Hashable, Sendable {
    case next
    /// 今日のその時刻（毎正時）。
    case hour(Int)
    case tomorrowMorning

    public var label: String {
        switch self {
        case .next: "次の枠"
        case .hour(let hour): "\(hour):00"
        case .tomorrowMorning: "明日の朝"
        }
    }

    /// 受け箱で選べる選択肢：次の枠、今より後の今日の時刻（作業時間の中の毎正時）、明日の朝。
    public static func options(now: Date, hours: WorkHours, calendar: Calendar) -> [CheckSlotChoice] {
        let today = calendar.startOfDay(for: now)
        let times = hours.range.filter { hour in
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: today).map { $0 > now } ?? false
        }
        return [.next] + times.map(CheckSlotChoice.hour) + [.tomorrowMorning]
    }
}

/// 時刻を選べる作業時間（始業から終業までの毎正時）。
public struct WorkHours: Equatable, Sendable {
    public static let standard = WorkHours(start: 9, end: 18)

    public let start: Int
    public let end: Int

    /// 0〜23時に収め、終業が始業より前なら始業にそろえる。
    public init(start: Int, end: Int) {
        self.start = min(max(start, 0), 23)
        self.end = min(max(end, self.start), 23)
    }

    public var range: ClosedRange<Int> { start...end }

    /// 「まだ」で送る先：次の正時。終業を過ぎるなら、翌日の始業。
    public func nextHour(after now: Date, calendar: Calendar) -> Date {
        let hour = calendar.component(.hour, from: now) + 1
        let today = calendar.startOfDay(for: now)
        if hour <= end {
            if hour < start {
                return calendar.date(bySettingHour: start, minute: 0, second: 0, of: today)!
            }
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: today)!
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        return calendar.date(bySettingHour: start, minute: 0, second: 0, of: tomorrow)!
    }
}

/// 1日の確認枠の時刻。
public struct CheckSlotSchedule: Equatable, Sendable {
    public struct Time: Hashable, Comparable, Sendable {
        public var hour: Int
        public var minute: Int

        public init(hour: Int, minute: Int) {
            self.hour = hour
            self.minute = minute
        }

        public static func < (lhs: Time, rhs: Time) -> Bool {
            (lhs.hour, lhs.minute) < (rhs.hour, rhs.minute)
        }
    }

    public static let standard = CheckSlotSchedule(times: [
        Time(hour: 10, minute: 0),
        Time(hour: 13, minute: 0),
        Time(hour: 15, minute: 0),
        Time(hour: 17, minute: 0),
    ])

    /// 早い順に並べ、重複を除いたもの。
    public let times: [Time]

    public init(times: [Time]) {
        precondition(!times.isEmpty, "確認枠が1つもない")
        self.times = Array(Set(times)).sorted()
    }

    /// `10:00, 13:00, 15:00` のような文字列から作る。区切りは「,」「、」と空白。読めなければ nil。
    public init?(text: String) {
        let parts = text.split { $0 == "," || $0 == "、" || $0.isWhitespace }
        var times: [Time] = []
        for part in parts {
            let pieces = part.replacingOccurrences(of: "：", with: ":").split(separator: ":")
            guard pieces.count == 2, let hour = Int(pieces[0]), let minute = Int(pieces[1]),
                  (0..<24).contains(hour), (0..<60).contains(minute)
            else { return nil }
            times.append(Time(hour: hour, minute: minute))
        }
        guard !times.isEmpty else { return nil }
        self.init(times: times)
    }

    /// `10:00, 13:00` の形の文字列。
    public var text: String {
        times.map { String(format: "%d:%02d", $0.hour, $0.minute) }.joined(separator: ", ")
    }

    /// 選び方に対応する確認の時刻。
    /// - 次の枠：今より後の、今日の最初の枠。なければ明日の最初の枠
    /// - 時刻：今日のその時刻
    /// - 明日の朝：明日の最初の枠
    public func date(for choice: CheckSlotChoice, now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!

        func first(_ candidates: [Time], on day: Date, after limit: Date?) -> Date? {
            candidates
                .compactMap { calendar.date(bySettingHour: $0.hour, minute: $0.minute, second: 0, of: day) }
                .first { limit == nil || $0 > limit! }
        }

        switch choice {
        case .next:
            return first(times, on: today, after: now) ?? first(times, on: tomorrow, after: nil)!
        case .hour(let hour):
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: today)!
        case .tomorrowMorning:
            return first(times, on: tomorrow, after: nil)!
        }
    }
}
