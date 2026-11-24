import Foundation

/// 返信確認を登録するときの選び方。時刻は入力させず、確認枠から決める。
public enum CheckSlotChoice: String, CaseIterable, Sendable {
    case next
    case afternoon
    case tomorrowMorning

    public var label: String {
        switch self {
        case .next: "次の枠"
        case .afternoon: "午後の枠"
        case .tomorrowMorning: "明日の朝"
        }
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
    /// - 午後の枠：今より後の、今日の12時以降の最初の枠。なければ明日の12時以降の最初の枠
    /// - 明日の朝：明日の最初の枠
    public func date(for choice: CheckSlotChoice, now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let afternoon = times.filter { $0.hour >= 12 }

        func first(_ candidates: [Time], on day: Date, after limit: Date?) -> Date? {
            candidates
                .compactMap { calendar.date(bySettingHour: $0.hour, minute: $0.minute, second: 0, of: day) }
                .first { limit == nil || $0 > limit! }
        }

        switch choice {
        case .next:
            return first(times, on: today, after: now) ?? first(times, on: tomorrow, after: nil)!
        case .afternoon:
            guard !afternoon.isEmpty else { return date(for: .next, now: now, calendar: calendar) }
            return first(afternoon, on: today, after: now) ?? first(afternoon, on: tomorrow, after: nil)!
        case .tomorrowMorning:
            return first(times, on: tomorrow, after: nil)!
        }
    }
}
