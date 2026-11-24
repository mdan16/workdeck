import Foundation

/// 現在時刻の取得元。テストで時刻を固定できるよう、`Date()` を直接呼ばずにこれを通す。
/// Swift 標準の `Clock` と名前が衝突するため `WorkdeckClock` とする。
public protocol WorkdeckClock: Sendable {
    func now() -> Date
}

public struct SystemClock: WorkdeckClock {
    public init() {}

    public func now() -> Date {
        Date()
    }
}

public struct FixedClock: WorkdeckClock {
    public var date: Date

    public init(_ date: Date) {
        self.date = date
    }

    public func now() -> Date {
        date
    }
}

/// Tasks の日付（`YYYY-MM-DD`）。時刻やタイムゾーンを持たない暦日として扱う。
public struct TaskDate: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        guard (1...9999).contains(year),
              components.isValidDate(in: Calendar(identifier: .gregorian))
        else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// `2026-11-23` の形だけを受け付ける。
    public init?<S: StringProtocol>(_ string: S) {
        let chars = Array(string)
        guard chars.count == 10, chars[4] == "-", chars[7] == "-" else { return nil }
        func number(_ range: Range<Int>) -> Int? {
            let part = chars[range]
            guard part.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return Int(String(part))
        }
        guard let y = number(0..<4), let m = number(5..<7), let d = number(8..<10) else { return nil }
        self.init(year: y, month: m, day: d)
    }

    public init(date: Date, calendar: Calendar) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.year = c.year!
        self.month = c.month!
        self.day = c.day!
    }

    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func < (lhs: TaskDate, rhs: TaskDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

extension TaskDate {
    private static let gregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private var noon: Date {
        Self.gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    public func adding(days: Int) -> TaskDate {
        TaskDate(date: Self.gregorian.date(byAdding: .day, value: days, to: noon)!, calendar: Self.gregorian)
    }

    /// `other` から何日後か。
    public func days(since other: TaskDate) -> Int {
        Self.gregorian.dateComponents([.day], from: other.noon, to: noon).day!
    }
}
