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

    @Test func dueChecksOldestFirst() {
        let now = TempVault.fixedNow
        let tasks = [
            located("- [ ] 新しい ^a"), located("- [ ] 古い ^b"), located("- [ ] まだ ^c"), located("- [x] 済み ^d"),
        ]
        let checks = ["a": now - 60, "b": now - 3600, "c": now + 60, "d": now - 60]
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
        #expect(DisplayRules.inbox(tasks).map(\.task.title) == ["受け箱のメモ"])
        #expect(DisplayRules.tomorrow(tasks, today: today).map(\.task.title) == ["明日やる"])
    }

    @Test func meetingMatchesParticipantTags() {
        let tasks = [
            located("- [ ] 資料を渡す #Aさん"),
            located("- [ ] 確認する #bさん #待ち"),
            located("- [ ] 関係ない #Cさん"),
            located("- [x] 済み #Aさん"),
        ]
        #expect(DisplayRules.meeting(tasks, participants: ["Aさん", "Bさん"]).map(\.task.title) == ["資料を渡す", "確認する"])
        #expect(DisplayRules.meeting(tasks, participants: []).isEmpty)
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

    @Test func focusRemaining() {
        let start = TempVault.fixedNow
        let focus = ModeState(mode: .focus, since: start)
        #expect(focus.focusRemaining(now: start + 600) == TimeInterval(40 * 60))
        #expect(focus.focusRemaining(now: start + 3600) == 0)
        #expect(ModeState(mode: .normal, since: start).focusRemaining(now: start) == nil)
    }
}

struct FrontmatterTests {
    func participants(_ text: String) -> [String] {
        Frontmatter.list(Vault.participantKeys, in: MarkdownDocument(data: Data(text.utf8))!)
    }

    @Test func styles() {
        #expect(participants("---\nparticipants: [Aさん, \"Bさん\"]\n---\n") == ["Aさん", "Bさん"])
        #expect(participants("---\n参加者: Aさん, Bさん\n---\n") == ["Aさん", "Bさん"])
        #expect(participants("---\ntitle: 定例\n参加者:\n  - \"[[Aさん]]\"\n  - '#Bさん'\ndate: 2026-11-23\n---\n本文") == ["Aさん", "Bさん"])
        #expect(participants("---\r\nparticipants: Aさん\r\n---\r\n") == ["Aさん"])
    }

    @Test func ignoresBodyAndNested() {
        #expect(participants("participants: Aさん\n") == [])
        #expect(participants("---\nmeta:\n  participants: Aさん\n---\n") == [])
        #expect(participants("---\nparticipants: Aさん\n") == [])  // 閉じていない
    }
}

struct ModeStateStoreTests {
    @Test func storesModeOrderAndNextSteps() throws {
        let temp = try TempVault()
        let store = StateStore(vaultRoot: temp.root, timeZone: TempVault.calendar.timeZone)
        #expect(try store.mode() == nil)
        let mode = ModeState(mode: .meeting, since: TempVault.fixedNow, meetingNote: "meetings/定例.md")
        try store.setMode(mode)
        #expect(try store.mode() == mode)
        try store.setMode(ModeState(mode: .normal, since: TempVault.fixedNow))
        #expect(try store.mode()?.meetingNote == nil)

        try store.setTodayOrder(["b", "a"])
        #expect(try store.todayOrder() == ["b", "a"])

        try store.setNextStep("  ログを見る ", blockID: "t1")
        #expect(try store.nextSteps() == ["t1": "ログを見る"])
        try store.setNextStep(" ", blockID: "t1")
        #expect(try store.nextSteps() == [:])
    }
}

struct WorkLogTotalTests {
    @Test func sumsSection() throws {
        let text = "## 予定\n- 09:00 - 12:00 予定は数えない\n## 作業時間\n- 09:30 - 10:00 a\n- 23:50 - 00:10 b\n- メモ\n## メモ\n- 13:00 - 14:00 c\n"
        let document = try #require(MarkdownDocument(data: Data(text.utf8)))
        #expect(WorkLogEntry.totalDuration(in: document) == 50 * 60)
    }

    @Test func meetingNotesInVault() throws {
        let temp = try TempVault()
        try temp.writeExternally("定例.md", "---\nparticipants: [Aさん]\n---\n")
        let notes = try temp.vault().meetingNotes()
        #expect(notes.map(\.path) == ["定例.md"])
        #expect(notes.first?.participants == ["Aさん"])
    }
}
