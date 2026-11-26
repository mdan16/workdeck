import Foundation
import Testing
@testable import WorkdeckCore

struct ScheduleEntryTests {
    func time(_ h: Int, _ m: Int = 0) -> ClockTime { ClockTime(hour: h, minute: m) }
    func range(_ a: ClockTime, _ b: ClockTime) -> TimeRange { TimeRange(start: a, end: b) }

    @Test(arguments: [
        "- 09:00 - 09:15 確認枠",
        "- 12:00 - 13:00 昼休み",
        "- 11:30 - 12:00 会議 定例",
        "- 10:00 - 11:30 集中 [[Projects/demo-project|PROJ-123 ログイン修正]] (mvq8f3ak)",
    ])
    func roundTrip(line: String) throws {
        let entry = try #require(ScheduleEntry.parse(line))
        #expect(entry.line == line)
    }

    @Test func readsVariants() throws {
        let checked = try #require(ScheduleEntry.parse("- [ ] 9:30 - 10:00 会議 朝会"))
        #expect(checked.range == range(time(9, 30), time(10)))
        #expect(checked.kind == .meeting("朝会"))
        let focus = try #require(ScheduleEntry.parse("- 10:00 - 11:30 集中 [[Projects/demo-project|ログイン修正]] (mvq8f3ak)"))
        #expect(focus.kind == .focus(taskID: "mvq8f3ak", path: "Projects/demo-project.md", title: "ログイン修正"))
    }

    @Test(arguments: [
        "- 09:30 - 10:00 確認枠・チャット",  // 知らない書き方
        "- 09:30 確認枠",
        "- [ ] 09:30 - 10:00 集中 PROJ-123",  // リンクがない
        "メモ",
        "",
    ])
    func unknownLines(line: String) {
        #expect(ScheduleEntry.parse(line) == nil)
    }
}

struct DayPlanTests {
    func time(_ h: Int, _ m: Int = 0) -> ClockTime { ClockTime(hour: h, minute: m) }
    func range(_ a: ClockTime, _ b: ClockTime) -> TimeRange { TimeRange(start: a, end: b) }

    let day = TimeRange(start: ClockTime(hour: 9), end: ClockTime(hour: 18))
    var routine: [ScheduleEntry] {
        DayPlan.routine(checkSlots: .standard, lunch: range(time(12), time(13)))
    }

    func task(_ title: String, id: String) -> LocatedTask {
        let line = "- [ ] \(title) ⏳ 2026-11-23 🆔 \(id)"
        return LocatedTask(path: "Projects/demo-project.md", line: 0, task: TaskItem(line: line)!, rawLine: line)
    }

    @Test func routineHasCheckSlotsAndLunch() {
        #expect(routine.map(\.line) == [
            "- 10:00 - 10:15 確認枠", "- 13:00 - 13:15 確認枠", "- 15:00 - 15:15 確認枠", "- 17:00 - 17:15 確認枠",
            "- 12:00 - 13:00 昼休み",
        ])
    }

    @Test func freeRangesSkipFixedAndBlocks() {
        var plan = DayPlan(meetings: [ScheduleEntry(range: range(time(11), time(11, 30)), kind: .meeting("定例"))])
        plan.place(task("ログイン修正", id: "aaaaaaaa"), taskID: "aaaaaaaa", minutes: 60, in: range(time(13, 15), time(15)))

        #expect(plan.freeRanges(day: day, routine: routine).map { "\($0.start.label)-\($0.end.label)" } == [
            "09:00-10:00", "10:15-11:00", "11:30-12:00", "14:15-15:00", "15:15-17:00", "17:15-18:00",
        ])
        // 集中ブロックを空きとして数えると、13:15-15:00 がまるごと空き
        let withoutBlocks = plan.freeRanges(day: day, routine: routine, includingBlocks: false)
        #expect(withoutBlocks.contains(range(time(13, 15), time(15))))
    }

    @Test func placeClipsToGap() {
        var plan = DayPlan()
        plan.place(task("長い", id: "bbbbbbbb"), taskID: "bbbbbbbb", minutes: 90, in: range(time(10, 15), time(11)))
        #expect(plan.blocks.first?.range == range(time(10, 15), time(11)))
        plan.remove(plan.blocks[0])
        #expect(plan.blocks.isEmpty)
    }

    @Test func capacity() {
        let plan = DayPlan(meetings: [ScheduleEntry(range: range(time(9), time(17)), kind: .meeting("終日研修"))])
        let today = (1...6).map { task("t\($0)", id: "t000000\($0)") }
        let estimates = ["t0000001": 60, "t0000002": 30]
        let capacity = DayCapacity(plan: plan, day: day, routine: routine, today: today, estimates: estimates)
        // 9:00-17:00 は会議、17:00-17:15 は確認枠 → 空きは 17:15-18:00 の 45分
        #expect(capacity.availableMinutes == 45)
        #expect(capacity.estimatedMinutes == 90)
        #expect(capacity.unestimatedCount == 4)
        #expect(capacity.isOverAvailable)
        #expect(capacity.isOverLimit)
    }
}

struct RescheduleTests {
    func time(_ h: Int, _ m: Int = 0) -> ClockTime { ClockTime(hour: h, minute: m) }
    func range(_ a: ClockTime, _ b: ClockTime) -> TimeRange { TimeRange(start: a, end: b) }
    let day = TimeRange(start: ClockTime(hour: 9), end: ClockTime(hour: 18))
    var routine: [ScheduleEntry] { DayPlan.routine(checkSlots: .standard, lunch: range(time(12), time(13))) }

    func block(_ title: String, _ a: ClockTime, _ b: ClockTime) -> ScheduleEntry {
        ScheduleEntry(range: range(a, b), kind: .focus(taskID: title, path: "p.md", title: title))
    }

    @Test func shiftsRemainingBlocksKeepingOrder() {
        let plan = DayPlan(
            meetings: [ScheduleEntry(range: range(time(14), time(15)), kind: .meeting("定例"))],
            blocks: [
                block("済み", time(9), time(9, 30)),
                block("A", time(10, 15), time(11, 15)),  // 60分（遅れた）
                block("B", time(11, 15), time(11, 45)),  // 30分
                block("C", time(13, 15), time(14, 45)),  // 90分
            ])
        // 11:02 に組み直す → 11:05 から。11:05-12:00 は55分なので A は入らず、15:15 からになる。
        // 順番を保つので B は A の後ろ。C は入りきらない
        let (next, overflow) = plan.rescheduled(from: time(11, 2), day: day, routine: routine)
        #expect(next.blocks.map { "\($0.title) \($0.range.start.label)-\($0.range.end.label)" } == [
            "済み 09:00-09:30", "A 15:15-16:15", "B 16:15-16:45",
        ])
        #expect(overflow.map(\.title) == ["C"])
        #expect(next.meetings == plan.meetings)
    }

    @Test func overflowWhenDayIsFull() {
        let plan = DayPlan(blocks: [block("A", time(16), time(17)), block("B", time(17, 15), time(18))])
        // 17:20 には A は終わっている。B（45分）は 17:20-18:00 に入らない
        let (next, overflow) = plan.rescheduled(from: time(17, 20), day: day, routine: routine)
        #expect(next.blocks.map(\.title) == ["A"])
        #expect(overflow.map(\.title) == ["B"])
    }

    @Test func roundsUpToFiveMinutes() {
        let plan = DayPlan(blocks: [block("A", time(9), time(9, 30))])
        let (next, _) = plan.rescheduled(from: time(9, 1), day: day, routine: routine)
        #expect(next.blocks.first?.range == range(time(9, 5), time(9, 35)))
    }

    @Test func startingNow() {
        let plan = DayPlan(
            meetings: [ScheduleEntry(range: range(time(11, 30), time(12)), kind: .meeting("定例"))],
            blocks: [block("A", time(10), time(11))])
        #expect(plan.starting(at: time(10, 1)).map(\.title) == ["A"])
        #expect(plan.starting(at: time(10, 2)).isEmpty)
        #expect(plan.starting(at: time(11, 30)).map(\.title) == ["定例"])
    }
}

struct DayPlanVaultTests {
    let daily = "Daily/2026-11-23.md"
    let location = DailyNoteLocation(folder: "Daily")
    let day = date("2026-11-23")

    func focus(_ start: Int, _ end: Int) -> ScheduleEntry {
        ScheduleEntry(
            range: TimeRange(start: ClockTime(hour: start), end: ClockTime(hour: end)),
            kind: .focus(taskID: "mvq8f3ak", path: "Projects/demo-project.md", title: "PROJ-123 ログイン修正"))
    }

    @Test func savesScheduleSectionOnly() throws {
        let temp = try TempVault()
        let before = try temp.text(daily)
        let vault = temp.vault()
        let routine = DayPlan.routine(checkSlots: CheckSlotSchedule(text: "10:00")!, lunch: nil)
        let plan = DayPlan(
            meetings: [ScheduleEntry(range: TimeRange(start: ClockTime(hour: 11, minute: 30), end: ClockTime(hour: 12)), kind: .meeting("定例"))],
            blocks: [focus(14, 15)])
        try vault.saveDayPlan(plan, routine: routine, on: day, location: location)

        // フィクスチャの `## 予定` の3行は読めない書き方（チェックボックス・リンクなし）なので残る
        let expected = before.replacingOccurrences(of: """
        ## 予定
        - [ ] 09:30 - 10:00 確認枠・チャット
        - [ ] 10:00 - 11:30 集中 PROJ-123 ログイン修正
        - [ ] 11:30 - 12:00 定例（会議）

        """, with: """
        ## 予定
        - 10:00 - 10:15 確認枠
        - 11:30 - 12:00 会議 定例
        - 14:00 - 15:00 集中 [[Projects/demo-project|PROJ-123 ログイン修正]] (mvq8f3ak)
        - [ ] 09:30 - 10:00 確認枠・チャット
        - [ ] 10:00 - 11:30 集中 PROJ-123 ログイン修正
        - [ ] 11:30 - 12:00 定例（会議）

        """)
        #expect(try temp.text(daily) == expected)

        // 読み直すと、会議と集中ブロックだけが戻る
        let reread = try #require(try vault.dayPlan(on: day, location: location))
        #expect(reread == plan)

        // もう一度保存しても、行が増えない
        try vault.saveDayPlan(reread, routine: routine, on: day, location: location)
        #expect(try temp.text(daily) == expected)
    }

    @Test func createsSectionBeforeWorkLog() throws {
        let temp = try TempVault()
        try temp.writeExternally("2026-11-24.md", "# 2026-11-24\n\n## 作業時間\n- 09:00 - 09:30 確認\n")
        try temp.vault().saveDayPlan(DayPlan(blocks: [focus(10, 11)]), routine: [], on: date("2026-11-24"), location: DailyNoteLocation())
        #expect(try temp.text("2026-11-24.md") == """
        # 2026-11-24

        ## 予定
        - 10:00 - 11:00 集中 [[Projects/demo-project|PROJ-123 ログイン修正]] (mvq8f3ak)

        ## 作業時間
        - 09:00 - 09:30 確認

        """)
    }

    @Test func appendsSectionAtEndKeepingNoTrailingNewline() throws {
        let temp = try TempVault()
        try temp.writeExternally("2026-11-24.md", "# 2026-11-24")
        try temp.vault().saveDayPlan(DayPlan(blocks: [focus(10, 11)]), routine: [], on: date("2026-11-24"), location: DailyNoteLocation())
        #expect(try temp.text("2026-11-24.md") == """
        # 2026-11-24

        ## 予定
        - 10:00 - 11:00 集中 [[Projects/demo-project|PROJ-123 ログイン修正]] (mvq8f3ak)

        """)
    }

    @Test func refusesWithoutDailyNote() throws {
        let temp = try TempVault()
        #expect(throws: DayPlanError.dailyNoteMissing(path: "Daily/2026-11-24.md")) {
            try temp.vault().saveDayPlan(DayPlan(), routine: [], on: date("2026-11-24"), location: location)
        }
        #expect(try temp.vault().dayPlan(on: date("2026-11-24"), location: location) == nil)
    }

    @Test func adoptThisWeek() throws {
        let temp = try TempVault()
        try temp.writeExternally("week.md", "- [ ] 資料を直す #今週 #docs 🆔 week0001\n")
        let vault = temp.vault()
        let tasks = try vault.tasks(in: "week.md")
        #expect(DisplayRules.thisWeek(tasks).count == 1)
        try vault.adoptThisWeek(tasks[0], on: date("2026-11-25"))
        #expect(try temp.text("week.md") == "- [ ] 資料を直す #docs ⏳ 2026-11-25 🆔 week0001\n")
    }

    @Test func estimatesInState() throws {
        let temp = try TempVault()
        let store = StateStore(vaultRoot: temp.root)
        try store.setEstimate(60, taskID: "a")
        try store.setEstimate(30, taskID: "b")
        try store.setEstimate(nil, taskID: "a")
        #expect(try store.estimates() == ["b": 30])
    }
}
