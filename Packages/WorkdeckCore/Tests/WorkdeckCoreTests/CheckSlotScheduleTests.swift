import Foundation
import Testing
@testable import WorkdeckCore

struct CheckSlotScheduleTests {
    let calendar = TempVault.calendar

    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    @Test(arguments: [
        // (今の時刻, 次の枠, 明日の朝)
        ((23, 9, 0), (23, 10), (24, 10)),
        ((23, 10, 0), (23, 13), (24, 10)),
        ((23, 12, 30), (23, 13), (24, 10)),
        ((23, 15, 30), (23, 17), (24, 10)),
        ((23, 17, 1), (24, 10), (24, 10)),
        ((23, 23, 59), (24, 10), (24, 10)),
    ] as [((Int, Int, Int), (Int, Int), (Int, Int))])
    func standardSlots(now: (Int, Int, Int), next: (Int, Int), morning: (Int, Int)) {
        let schedule = CheckSlotSchedule.standard
        let current = at(now.0, now.1, now.2)
        #expect(schedule.date(for: .next, now: current, calendar: calendar) == at(next.0, next.1))
        #expect(schedule.date(for: .tomorrowMorning, now: current, calendar: calendar) == at(morning.0, morning.1))
    }

    @Test func hourIsToday() {
        #expect(CheckSlotSchedule.standard.date(for: .hour(14), now: at(23, 11, 30), calendar: calendar) == at(23, 14))
    }

    @Test func optionsAreFutureHoursInWorkHours() {
        let hours = WorkHours(start: 9, end: 18)
        #expect(CheckSlotChoice.options(now: at(23, 11, 30), hours: hours, calendar: calendar)
            == [.next] + (12...18).map(CheckSlotChoice.hour) + [.tomorrowMorning])
        // ちょうど正時なら、その時刻は過ぎたものとして出さない
        #expect(CheckSlotChoice.options(now: at(23, 18, 0), hours: hours, calendar: calendar) == [.next, .tomorrowMorning])
        #expect(CheckSlotChoice.options(now: at(23, 7, 0), hours: hours, calendar: calendar).count == 2 + 10)
        #expect(CheckSlotChoice.hour(9).label == "9:00")
    }

    @Test(arguments: [
        // (今の時刻, 「まだ」で送る先)
        ((23, 9, 0), (23, 10)),
        ((23, 13, 59), (23, 14)),
        ((23, 17, 30), (23, 18)),
        ((23, 18, 0), (24, 9)),
        ((23, 23, 10), (24, 9)),
        ((23, 6, 15), (23, 9)),
    ] as [((Int, Int, Int), (Int, Int))])
    func nextHour(now: (Int, Int, Int), expected: (Int, Int)) {
        let hours = WorkHours(start: 9, end: 18)
        #expect(hours.nextHour(after: at(now.0, now.1, now.2), calendar: calendar) == at(expected.0, expected.1))
    }

    @Test func workHoursAreClamped() {
        #expect(WorkHours(start: 20, end: 8) == WorkHours(start: 20, end: 20))
        #expect(WorkHours(start: -1, end: 30) == WorkHours(start: 0, end: 23))
    }

    @Test func monthBoundary() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 18))!
        let expected = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        #expect(CheckSlotSchedule.standard.date(for: .next, now: now, calendar: calendar) == expected)
    }

    @Test func timesAreSortedAndUnique() {
        let schedule = CheckSlotSchedule(times: [.init(hour: 15, minute: 0), .init(hour: 10, minute: 0), .init(hour: 15, minute: 0)])
        #expect(schedule.times == [.init(hour: 10, minute: 0), .init(hour: 15, minute: 0)])
    }
}
