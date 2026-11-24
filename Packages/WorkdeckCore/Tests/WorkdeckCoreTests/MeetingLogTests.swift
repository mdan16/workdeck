import Foundation
import Testing
@testable import WorkdeckCore

struct MeetingLogTests {
    let project = "Projects/demo-project.md"
    let daily = "Daily/2026-11-23.md"

    func setUp(_ temp: TempVault) throws {
        try FileManager.default.createDirectory(at: temp.root.appending(path: ".obsidian"), withIntermediateDirectories: true)
        try temp.writeExternally(".obsidian/daily-notes.json", #"{"folder": "Daily/", "format": "YYYY-MM-DD"}"#)
    }

    func log(_ temp: TempVault, _ clock: TestClock) -> MeetingLog {
        MeetingLog(vaultRoot: temp.root, clock: clock, calendar: TempVault.calendar)
    }

    func meeting(note: String? = nil, title: String? = nil) -> ModeState {
        ModeState(mode: .meeting, since: TempVault.fixedNow, meetingNote: note, meetingTitle: title)
    }

    @Test func startStopsTheRunningTimer() throws {
        let temp = try TempVault()
        try setUp(temp)
        let clock = TestClock()
        let timer = WorkTimer(vaultRoot: temp.root, clock: clock, calendar: TempVault.calendar)
        let task = try #require(try temp.vault().tasks(in: project).first { $0.task.taskID == "mvq8f3ak" })
        try timer.start(task)
        clock.advance(minutes: 20)

        guard case .recorded = try log(temp, clock).start() else {
            Issue.record("計測中のタスクが記録されなかった")
            return
        }
        #expect(try timer.current() == nil)
        #expect(try temp.text(daily).contains("- 09:00 - 09:20 [[Projects/demo-project|PROJ-123 ログイン修正]] (mvq8f3ak)\n"))
    }

    @Test func startWithoutTimer() throws {
        let temp = try TempVault()
        try setUp(temp)
        #expect(try log(temp, TestClock()).start() == nil)
    }

    @Test func doesNotStartWithoutTodaysDailyNote() throws {
        let temp = try TempVault()
        // 設定がなければ Vault 直下の YYYY-MM-DD.md。まだない
        #expect(throws: WorkTimerError.dailyNoteMissing(path: "2026-11-23.md")) {
            try log(temp, TestClock()).start()
        }
    }

    @Test func finishWritesToWorkLogSection() throws {
        let temp = try TempVault()
        try setUp(temp)
        let before = try temp.text(daily)
        let clock = TestClock()
        clock.advance(minutes: 45)

        let entry = try log(temp, clock).finish(meeting(note: "Meetings/2026-11-23 定例.md", title: "定例"))
        #expect(entry?.line(calendar: TempVault.calendar) == "- 09:00 - 09:45 [[Meetings/2026-11-23 定例|定例]] #会議")
        #expect(try temp.text(daily) == before.replacingOccurrences(
            of: "- 09:30 - 10:00 確認枠\n",
            with: "- 09:30 - 10:00 確認枠\n- 09:00 - 09:45 [[Meetings/2026-11-23 定例|定例]] #会議\n"))
    }

    @Test func shortMeetingIsNotRecorded() throws {
        let temp = try TempVault()
        try setUp(temp)
        let before = try temp.data(daily)
        let clock = TestClock()
        clock.advance(minutes: 0.5)
        #expect(try log(temp, clock).finish(meeting()) == nil)
        #expect(try temp.data(daily) == before)
    }

    @Test func lineWithoutNoteOrTitle() {
        let calendar = TempVault.calendar
        let start = TempVault.fixedNow
        let end = start + 30 * 60
        #expect(MeetingLogEntry(start: start, end: end).line(calendar: calendar) == "- 09:00 - 09:30 会議 #会議")
        #expect(MeetingLogEntry(start: start, end: end, title: " 1on1 ").line(calendar: calendar) == "- 09:00 - 09:30 1on1 #会議")
        #expect(MeetingLogEntry(start: start, end: end, title: " ", note: "Meetings/定例.md").line(calendar: calendar)
            == "- 09:00 - 09:30 [[Meetings/定例|定例]] #会議")
        #expect(MeetingLogEntry(start: start, end: end, title: "A|B [案]", note: "定例.md").line(calendar: calendar)
            == "- 09:00 - 09:30 [[定例|A｜B ［案］]] #会議")
    }
}
