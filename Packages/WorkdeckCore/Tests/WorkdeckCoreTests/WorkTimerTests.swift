import Foundation
import Testing
@testable import WorkdeckCore

struct WorkTimerTests {
    let project = "Projects/demo-project.md"
    let daily = "Daily/2026-11-23.md"

    func setUp(_ temp: TempVault) throws {
        // デイリーノートは Daily/ に置く設定
        try FileManager.default.createDirectory(at: temp.root.appending(path: ".obsidian"), withIntermediateDirectories: true)
        try temp.writeExternally(".obsidian/daily-notes.json", #"{"folder": "Daily/", "format": "YYYY-MM-DD"}"#)
    }

    func timer(_ temp: TempVault, _ clock: TestClock, ids: [String] = ["tnew1"]) -> WorkTimer {
        WorkTimer(vaultRoot: temp.root, clock: clock, calendar: TempVault.calendar,
                  idGenerator: SequenceCandidates(ids).generator)
    }

    func task(_ temp: TempVault, _ taskID: String?) throws -> LocatedTask {
        try #require(try temp.vault().tasks(in: project).first { $0.task.taskID == taskID })
    }

    @Test func startAndStopRecordsToDailyNote() throws {
        let temp = try TempVault()
        try setUp(temp)
        let before = try temp.text(daily)
        let clock = TestClock()  // 09:00
        let timer = timer(temp, clock)

        let started = try timer.start(task(temp, "mvq8f3ak"))
        #expect(started.session.title == "PROJ-123 ログイン修正")
        #expect(started.previous == nil)
        #expect(try timer.current() == started.session)

        clock.advance(minutes: 25)
        guard case .recorded(let entry) = try timer.stop() else {
            Issue.record("記録されなかった")
            return
        }
        #expect(entry.line(calendar: TempVault.calendar) == "- 09:00 - 09:25 [[Projects/demo-project|PROJ-123 ログイン修正]] (mvq8f3ak)")
        #expect(try timer.current() == nil)

        // 「## 作業時間」の既存の行の後ろに入り、他は変わらない
        #expect(try temp.text(daily) == before.replacingOccurrences(
            of: "- 09:30 - 10:00 確認枠\n",
            with: "- 09:30 - 10:00 確認枠\n- 09:00 - 09:25 [[Projects/demo-project|PROJ-123 ログイン修正]] (mvq8f3ak)\n"))
    }

    @Test func switchingRecordsThePreviousTask() throws {
        let temp = try TempVault()
        try setUp(temp)
        let clock = TestClock()
        let timer = timer(temp, clock)

        try timer.start(task(temp, "mvq8f3ak"))
        clock.advance(minutes: 30)
        let switched = try timer.start(task(temp, "mvq2k9mb"))
        guard case .recorded = switched.previous else {
            Issue.record("切り替え前のタスクが記録されなかった")
            return
        }
        clock.advance(minutes: 15)
        try timer.stop()

        let lines = try temp.text(daily).split(separator: "\n").filter { $0.hasPrefix("- 09:") }
        #expect(lines == [
            "- 09:30 - 10:00 確認枠",
            "- 09:00 - 09:30 [[Projects/demo-project|PROJ-123 ログイン修正]] (mvq8f3ak)",
            "- 09:30 - 09:45 [[Projects/demo-project|Bさんの変更を確認]] (mvq2k9mb)",
        ])
    }

    @Test func startingTheSameTaskKeepsRunning() throws {
        let temp = try TempVault()
        try setUp(temp)
        let clock = TestClock()
        let timer = timer(temp, clock)
        let first = try timer.start(task(temp, "mvq8f3ak"))
        clock.advance(minutes: 5)
        #expect(try timer.start(task(temp, "mvq8f3ak")).session == first.session)
    }

    @Test func shortSessionIsNotRecorded() throws {
        let temp = try TempVault()
        try setUp(temp)
        let before = try temp.data(daily)
        let clock = TestClock()
        let timer = timer(temp, clock)
        try timer.start(task(temp, "mvq8f3ak"))
        clock.advance(minutes: 0.5)
        #expect(try timer.stop() == .tooShort)
        #expect(try temp.data(daily) == before)
        #expect(try timer.current() == nil)
        // 計測していなければ nil
        #expect(try timer.stop() == nil)
    }

    @Test func shortSessionBeforeSwitchIsReported() throws {
        let temp = try TempVault()
        try setUp(temp)
        let clock = TestClock()
        let timer = timer(temp, clock)
        try timer.start(task(temp, "mvq8f3ak"))
        clock.advance(minutes: 0.5)
        #expect(try timer.start(task(temp, "mvq2k9mb")).previous == .tooShort)
    }

    @Test func taskWithoutIDGetsOne() throws {
        let temp = try TempVault()
        try setUp(temp)
        let timer = timer(temp, TestClock(), ids: ["tnew1"])
        let session = try timer.start(task(temp, nil)).session
        #expect(session.taskID == "tnew1")
        #expect(try temp.text(project).contains("- [ ] 打ち上げのお店を探す 🍣 #雑務 🆔 tnew1\n"))
    }

    @Test func doesNotStartWithoutTodaysDailyNote() throws {
        let temp = try TempVault()
        // 設定がなければ Vault 直下の YYYY-MM-DD.md。まだない
        let before = try temp.data(project)
        let timer = timer(temp, TestClock())
        #expect(throws: WorkTimerError.dailyNoteMissing(path: "2026-11-23.md")) {
            try timer.start(task(temp, nil))
        }
        // ID も付けず、タイマーも始めない
        #expect(try temp.data(project) == before)
        #expect(try timer.current() == nil)
    }

    @Test func missingDailyNoteKeepsTheRunningTimer() throws {
        let temp = try TempVault()
        try setUp(temp)
        let clock = TestClock()
        let timer = timer(temp, clock)
        let running = try timer.start(task(temp, "mvq8f3ak")).session

        // 日付が変わり、翌日のデイリーノートはまだない
        clock.advance(minutes: 24 * 60)
        #expect(throws: WorkTimerError.dailyNoteMissing(path: "Daily/2026-11-24.md")) {
            try timer.start(task(temp, "mvq2k9mb"))
        }
        #expect(try timer.current() == running)
    }

    @Test func doesNotStartInMeetingMode() throws {
        let temp = try TempVault()
        try setUp(temp)
        let clock = TestClock()
        let store = StateStore(vaultRoot: temp.root, timeZone: TempVault.calendar.timeZone)
        try store.setMode(ModeState(mode: .meeting, since: clock.now()))
        let timer = timer(temp, clock)
        #expect(throws: WorkTimerError.inMeeting) {
            try timer.start(task(temp, "mvq8f3ak"))
        }
        #expect(try timer.current() == nil)

        try store.setMode(ModeState(mode: .normal, since: clock.now()))
        #expect(try timer.start(task(temp, "mvq8f3ak")).session.taskID == "mvq8f3ak")
    }

    @Test func dailyNoteOnlyInICloudCounts() throws {
        let temp = try TempVault()
        try temp.writeExternally(".2026-11-23.md.icloud", "")
        #expect(try temp.vault().fileExists("2026-11-23.md"))
        #expect(try !temp.vault().fileExists("2026-11-24.md"))
    }

    @Test func survivesRestart() throws {
        let temp = try TempVault()
        try setUp(temp)
        let clock = TestClock()
        try timer(temp, clock).start(task(temp, "mvq8f3ak"))
        // アプリを起動し直したつもりで、別のインスタンスから読む
        let session = try #require(try timer(temp, clock).current())
        #expect(session.taskID == "mvq8f3ak")
        #expect(session.startedAt == TempVault.fixedNow)
    }
}

struct WorkLogTests {
    let calendar = TempVault.calendar
    let entry = WorkLogEntry(
        start: TempVault.fixedNow, end: TempVault.fixedNow + 1800,
        title: "a|b [c]", path: "Inbox.md", taskID: "t1111")

    @Test func lineEscapesLinkCharacters() {
        #expect(entry.line(calendar: calendar) == "- 09:00 - 09:30 [[Inbox|a｜b ［c］]] (t1111)")
    }

    func inserted(_ text: String) throws -> String {
        var document = try #require(MarkdownDocument(data: Data(text.utf8)))
        document.insertWorkLog("- X")
        return String(decoding: document.data, as: UTF8.self)
    }

    @Test func insertsAtEndOfSection() throws {
        #expect(try inserted("# d\n## 作業時間\n- A\n\n## メモ\nx\n") == "# d\n## 作業時間\n- A\n- X\n\n## メモ\nx\n")
        #expect(try inserted("## 作業時間\n\n## メモ\n") == "## 作業時間\n- X\n\n## メモ\n")
        #expect(try inserted("## 作業時間\n- A\n### 小見出し\n") == "## 作業時間\n- A\n- X\n### 小見出し\n")
    }

    @Test func keepsMissingTrailingNewlineAndCRLF() throws {
        #expect(try inserted("## 作業時間\r\n- A") == "## 作業時間\r\n- A\r\n- X")
    }

    @Test func addsSectionWhenMissing() throws {
        #expect(try inserted("# d\nmemo") == "# d\nmemo\n\n## 作業時間\n- X\n")
        #expect(try inserted("# d\n\n") == "# d\n\n## 作業時間\n- X\n")
        #expect(try inserted("") == "## 作業時間\n- X\n")
        // 「#タグ」は見出しではない
        #expect(try inserted("## 作業時間\n- A\n#タグ\n") == "## 作業時間\n- A\n#タグ\n- X\n")
    }
}

struct DailyNoteLocationTests {
    let day = date("2026-01-05")

    @Test(arguments: [
        ("YYYY-MM-DD", "2026-01-05.md"),
        ("YYYY/MM/YYYY-MM-DD", "2026/01/2026-01-05.md"),
        ("YY.M.D", "26.1.5.md"),
        ("[日報] YYYY-MM-DD", "日報 2026-01-05.md"),
        ("YYYY-MM-DD ddd", "2026-01-05.md"),  // 曜日には対応しないので既定の書式
    ])
    func formats(format: String, expected: String) {
        #expect(DailyNoteLocation(format: format).path(for: day) == expected)
    }

    @Test func readsObsidianSettings() throws {
        let temp = try TempVault()
        #expect(DailyNoteLocation.load(vaultRoot: temp.root) == DailyNoteLocation())

        try FileManager.default.createDirectory(at: temp.root.appending(path: ".obsidian"), withIntermediateDirectories: true)
        try temp.writeExternally(".obsidian/daily-notes.json", #"{"folder": "/Journal/Daily/", "format": "", "template": "t"}"#)
        let location = DailyNoteLocation.load(vaultRoot: temp.root)
        #expect(location == DailyNoteLocation(folder: "Journal/Daily", format: "YYYY-MM-DD"))
        #expect(location.path(for: day) == "Journal/Daily/2026-01-05.md")
    }
}
