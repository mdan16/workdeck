import Foundation
import Testing
@testable import WorkdeckCore

struct DisplayRulesTests {
    let today = date("2026-11-23")

    func located(_ line: String, path: String = "p.md", at index: Int = 0) -> LocatedTask {
        LocatedTask(path: path, line: index, task: TaskItem(line: line)!, rawLine: line)
    }

    @Test func todayFiltersAndOrders() {
        let tasks = [
            located("- [ ] 予定なし ^a"),
            located("- [ ] 明日 ⏳ 2026-11-24 ^b"),
            located("- [x] 完了 ⏳ 2026-11-23 ^c"),
            located("- [ ] 古い予定 ⏳ 2026-11-20 ^d"),
            located("- [ ] 期限が近い ⏳ 2026-11-23 📅 2026-11-25 ^e"),
            located("- [ ] 期限が遠い ⏳ 2026-11-22 📅 2026-12-10 ^f"),
            located("- [ ] 並べた2番目 ⏳ 2026-11-23 ^g"),
            located("- [ ] 並べた1番目 ⏳ 2026-11-23 ^h"),
            located("- [ ] 作成が新しい ⏳ 2026-11-20 ➕ 2026-11-19"),
            located("- [ ] 作成が古い ⏳ 2026-11-20 ➕ 2026-11-01"),
            located("- [/] 進行中 ⏳ 2026-11-23 ^i"),
        ]
        let titles = DisplayRules.today(tasks, today: today, order: ["h", "zzz", "g"]).map(\.task.title)
        #expect(titles == [
            "並べた1番目", "並べた2番目",
            // 期限が近い順
            "期限が近い", "期限が遠い",
            // 期限なし：予定日が古い順 → 作成日順
            "作成が古い", "作成が新しい", "古い予定",
            "進行中",
        ])
    }

    @Test func carryOver() {
        #expect(DisplayRules.carryOverDays(TaskItem(line: "- [ ] a ⏳ 2026-11-21")!, today: today) == 2)
        #expect(DisplayRules.carryOverDays(TaskItem(line: "- [ ] a ⏳ 2026-11-22")!, today: today) == nil)
        #expect(DisplayRules.carryOverDays(TaskItem(line: "- [ ] a ⏳ 2026-10-31")!, today: today) == 23)
        #expect(DisplayRules.carryOverDays(TaskItem(line: "- [ ] a")!, today: today) == nil)
    }

    @Test func todayIncludesStartAndDue() {
        let tasks = [
            located("- [ ] 開始日が今日 🛫 2026-11-23"),
            located("- [ ] 開始日が明日 🛫 2026-11-24"),
            located("- [ ] 期限切れ 📅 2026-11-20"),
            located("- [ ] 期限が今日 📅 2026-11-23"),
            located("- [ ] 期限が明日 📅 2026-11-24"),
            located("- [ ] 予定日が明日で開始日が昨日 ⏳ 2026-11-24 🛫 2026-11-22"),
            located("- [x] 済み 🛫 2026-11-20 📅 2026-11-20"),
        ]
        let titles = DisplayRules.today(tasks, today: today, order: []).map(\.task.title)
        #expect(titles == [
            // 期限が近い順
            "期限切れ", "期限が今日",
            // 期限なし：予定日が古い順 → 予定日なしは開始日が古い順
            "予定日が明日で開始日が昨日", "開始日が今日",
        ])
    }

    @Test func todayBadge() {
        #expect(DisplayRules.todayBadge(TaskItem(line: "- [ ] a 📅 2026-11-20")!, today: today) == "期限切れ3日")
        #expect(DisplayRules.todayBadge(TaskItem(line: "- [ ] a 📅 2026-11-22")!, today: today) == "期限切れ1日")
        #expect(DisplayRules.todayBadge(TaskItem(line: "- [ ] a 📅 2026-11-23")!, today: today) == nil)
        // 期限切れなら持ち越しの代わりに出す
        #expect(DisplayRules.todayBadge(TaskItem(line: "- [ ] a ⏳ 2026-11-10 📅 2026-11-22")!, today: today) == "期限切れ1日")
        #expect(DisplayRules.todayBadge(TaskItem(line: "- [ ] a ⏳ 2026-11-10 📅 2026-11-30")!, today: today) == "13日持ち越し")
        // 開始日だけでは持ち越しにしない
        #expect(DisplayRules.todayBadge(TaskItem(line: "- [ ] a 🛫 2026-11-10")!, today: today) == nil)
    }

    @Test func dueChecksOldestFirst() {
        let now = TempVault.fixedNow
        let tasks = [
            located("- [ ] 新しい ^a"), located("- [ ] 古い ^b"), located("- [ ] まだ ^c"), located("- [x] 済み ^d"),
        ]
        let checks = ["a": now - 60, "b": now - 3600, "c": now + 60, "d": now - 60].mapValues { ReplyCheck(due: $0) }
        #expect(DisplayRules.dueChecks(tasks, checks: checks, now: now).map(\.task.task.title) == ["古い", "新しい"])
    }

    @Test func waitingInboxTomorrow() {
        let tasks = [
            located("- [ ] 返信待ち #待ち"),
            located("- [x] 済んだ待ち #待ち"),
            located("- [ ] 受け箱のメモ", path: "Inbox.md"),
            located("- [x] 受け箱の済み", path: "Inbox.md"),
            located("- [ ] 明日やる ⏳ 2026-11-24"),
        ]
        #expect(DisplayRules.waiting(tasks).map(\.task.title) == ["返信待ち"])
        #expect(DisplayRules.replying(tasks + [located("- [ ] こちらから返信 #返信")]).map(\.task.title) == ["こちらから返信"])
        #expect(DisplayRules.inbox(tasks).map(\.task.title) == ["受け箱のメモ"])
        #expect(DisplayRules.tomorrow(tasks, today: today).map(\.task.title) == ["明日やる"])
    }

    @Test func move() {
        #expect(DisplayRules.move("c", by: -1, in: ["a", "b", "c"]) == ["a", "c", "b"])
        #expect(DisplayRules.move("a", by: -1, in: ["a", "b", "c"]) == ["a", "b", "c"])
        #expect(DisplayRules.move("a", by: 5, in: ["a", "b", "c"]) == ["b", "c", "a"])
        #expect(DisplayRules.move("x", by: 1, in: ["a"]) == ["a"])
    }

    @Test func dateArithmetic() {
        #expect(date("2026-11-30").adding(days: 1) == date("2026-12-01"))
        #expect(date("2026-12-31").adding(days: 1) == date("2027-01-01"))
        #expect(date("2026-03-01").adding(days: -1) == date("2026-02-28"))
        #expect(date("2026-11-23").days(since: date("2026-10-31")) == 23)
    }

    @Test func focusLengthIsChosen() {
        let start = TempVault.fixedNow
        let focus = ModeState(mode: .focus, since: start, focusMinutes: 90)
        #expect(focus.focusRemaining(now: start + 3600) == TimeInterval(30 * 60))
        #expect(ModeState(mode: .focus, since: start).focusLength == 50)
    }

    @Test func focusChoicesText() {
        #expect(WorkMode.focusChoices(text: "50, 15、25 90分 25") == [15, 25, 50, 90])
        #expect(WorkMode.focusChoices(text: "") == nil)
        #expect(WorkMode.focusChoices(text: "0, 25") == nil)
        #expect(WorkMode.focusChoices(text: "25, あ") == nil)
    }

    @Test func focusRemaining() {
        let start = TempVault.fixedNow
        let focus = ModeState(mode: .focus, since: start)
        #expect(focus.focusRemaining(now: start + 600) == TimeInterval(40 * 60))
        #expect(focus.focusRemaining(now: start + 3600) == 0)
        #expect(ModeState(mode: .normal, since: start).focusRemaining(now: start) == nil)
    }
}

struct ModeStateStoreTests {
    @Test func storesModeOrderAndNextSteps() throws {
        let temp = try TempVault()
        let store = StateStore(vaultRoot: temp.root, timeZone: TempVault.calendar.timeZone)
        #expect(try store.mode() == nil)
        let mode = ModeState(mode: .meeting, since: TempVault.fixedNow, meetingNote: "meetings/定例.md", meetingTitle: "定例")
        try store.setMode(mode)
        #expect(try store.mode() == mode)
        try store.setMode(ModeState(mode: .normal, since: TempVault.fixedNow))
        #expect(try store.mode()?.meetingNote == nil)
        #expect(try store.mode()?.meetingTitle == nil)

        let focus = ModeState(mode: .focus, since: TempVault.fixedNow, focusMinutes: 25)
        try store.setMode(focus)
        #expect(try store.mode() == focus)

        try store.setTodayOrder(["b", "a"])
        #expect(try store.todayOrder() == ["b", "a"])

        try store.setNextStep("  ログを見る ", taskID: "t1")
        #expect(try store.nextSteps() == ["t1": "ログを見る"])
        try store.setNextStep(" ", taskID: "t1")
        #expect(try store.nextSteps() == [:])
    }
}

struct WorkLogTotalTests {
    @Test func sumsSection() throws {
        let text = "## 予定\n- 09:00 - 12:00 予定は数えない\n## 作業時間\n- 09:30 - 10:00 a\n- 23:50 - 00:10 b\n- メモ\n## メモ\n- 13:00 - 14:00 c\n"
        let document = try #require(MarkdownDocument(data: Data(text.utf8)))
        #expect(WorkLogEntry.totals(in: document) == WorkLogTotals(work: 50 * 60))
    }

    @Test func separatesMeetings() throws {
        let text = "## 作業時間\n- 09:30 - 10:00 a\n- 10:00 - 10:45 [[定例|定例]] #会議\n- 11:00 - 11:15 会議 #会議\n- 13:00 - 13:20 #会議の準備\n"
        let document = try #require(MarkdownDocument(data: Data(text.utf8)))
        #expect(WorkLogEntry.totals(in: document) == WorkLogTotals(work: 50 * 60, meeting: 60 * 60))
    }

    @Test func notesNewestFirst() throws {
        let temp = try TempVault()
        try temp.writeExternally("定例.md", "")
        for path in TempVault.fixturePaths {
            let modified = Date(timeIntervalSinceNow: path == "Inbox.md" ? -3600 : -7200)
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: temp.root.appending(path: path).path)
        }
        let notes = try temp.vault().notesByModified()
        #expect(Set(notes) == Set(TempVault.fixturePaths + ["定例.md"]))
        #expect(notes.prefix(2) == ["定例.md", "Inbox.md"])
    }
}
