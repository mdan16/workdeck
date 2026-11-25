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

    func slot(_ hour: Int, _ minute: Int = 0) -> CheckSlotChoice {
        .slot(CheckSlotSchedule.Time(hour: hour, minute: minute))
    }

    @Test func slotIsToday() {
        #expect(CheckSlotSchedule.standard.date(for: slot(15), now: at(23, 11, 30), calendar: calendar) == at(23, 15))
    }

    @Test func optionsAreRemainingSlotsAndTomorrow() {
        let schedule = CheckSlotSchedule.standard
        #expect(CheckSlotChoice.options(now: at(23, 11, 30), schedule: schedule, calendar: calendar)
            == [slot(13), slot(15), slot(17), .tomorrowMorning])
        // ちょうど枠の時刻なら、その枠は過ぎたものとして出さない
        #expect(CheckSlotChoice.options(now: at(23, 17, 0), schedule: schedule, calendar: calendar) == [.tomorrowMorning])
        #expect(CheckSlotChoice.options(now: at(23, 8, 0), schedule: schedule, calendar: calendar).count == 4 + 1)

        let hourly = CheckSlotSchedule(text: "9:00, 9:30, 10:00")!
        #expect(CheckSlotChoice.options(now: at(23, 9, 10), schedule: hourly, calendar: calendar)
            == [slot(9, 30), slot(10), .tomorrowMorning])
        #expect(slot(9, 30).label == "9:30")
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
