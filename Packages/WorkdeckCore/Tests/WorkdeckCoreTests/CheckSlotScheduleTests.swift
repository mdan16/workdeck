import Foundation
import Testing
@testable import WorkdeckCore

struct CheckSlotScheduleTests {
    let calendar = TempVault.calendar

    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    @Test(arguments: [
        // (今の時刻, 次の枠, 午後の枠, 明日の朝)
        ((23, 9, 0), (23, 10), (23, 13), (24, 10)),
        ((23, 10, 0), (23, 13), (23, 13), (24, 10)),
        ((23, 12, 30), (23, 13), (23, 13), (24, 10)),
        ((23, 15, 30), (23, 17), (23, 17), (24, 10)),
        ((23, 17, 1), (24, 10), (24, 13), (24, 10)),
        ((23, 23, 59), (24, 10), (24, 13), (24, 10)),
    ] as [((Int, Int, Int), (Int, Int), (Int, Int), (Int, Int))])
    func standardSlots(now: (Int, Int, Int), next: (Int, Int), afternoon: (Int, Int), morning: (Int, Int)) {
        let schedule = CheckSlotSchedule.standard
        let current = at(now.0, now.1, now.2)
        #expect(schedule.date(for: .next, now: current, calendar: calendar) == at(next.0, next.1))
        #expect(schedule.date(for: .afternoon, now: current, calendar: calendar) == at(afternoon.0, afternoon.1))
        #expect(schedule.date(for: .tomorrowMorning, now: current, calendar: calendar) == at(morning.0, morning.1))
    }

    @Test func monthBoundary() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 18))!
        let expected = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        #expect(CheckSlotSchedule.standard.date(for: .next, now: now, calendar: calendar) == expected)
    }

    @Test func noAfternoonSlotFallsBackToNext() {
        let schedule = CheckSlotSchedule(times: [.init(hour: 9, minute: 30), .init(hour: 11, minute: 0)])
        #expect(schedule.date(for: .afternoon, now: at(23, 10), calendar: calendar) == at(23, 11))
    }

    @Test func timesAreSortedAndUnique() {
        let schedule = CheckSlotSchedule(times: [.init(hour: 15, minute: 0), .init(hour: 10, minute: 0), .init(hour: 15, minute: 0)])
        #expect(schedule.times == [.init(hour: 10, minute: 0), .init(hour: 15, minute: 0)])
    }
}
