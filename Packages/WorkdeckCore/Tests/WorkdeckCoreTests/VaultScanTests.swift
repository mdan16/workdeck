import Foundation
import Testing
@testable import WorkdeckCore

struct VaultScanTests {
    @Test func listsMarkdownFilesExceptHidden() throws {
        let temp = try TempVault()
        try FileManager.default.createDirectory(at: temp.root.appending(path: ".obsidian"), withIntermediateDirectories: true)
        try temp.writeExternally(".obsidian/hidden.md", "- [ ] 隠し")
        try temp.writeExternally("note.txt", "- [ ] テキスト")
        #expect(try temp.vault().markdownFiles() == ["Daily/2026-11-23.md", "Inbox.md", "Projects/demo-project.md"])
    }

    @Test func allTasksAcrossFiles() throws {
        let temp = try TempVault()
        let tasks = try temp.vault().allTasks()
        #expect(tasks.count == 3 + 3 + 8)
        #expect(Set(tasks.map(\.path)) == ["Daily/2026-11-23.md", "Inbox.md", "Projects/demo-project.md"])
    }

    @Test func pickerOrder() throws {
        let temp = try TempVault()
        let tasks = try temp.vault().allTasks()
        let today = date("2026-11-23")
        let titles = TaskPicker.candidates(from: tasks, today: today).map(\.task.title)
        // 予定日が今日以前のもの（古い順）が先。完了済みは出ない。明日以降の予定のものは後ろ
        #expect(titles.first == "Bさんの変更を確認")
        #expect(!titles.contains("設計メモを書く"))
        #expect(titles.contains("進行中の調査"))
        #expect(titles.firstIndex(of: "PROJ-123 ログイン修正")! > titles.firstIndex(of: "ログ調査の手順をまとめる")!)
    }

    @Test func pickerQuery() throws {
        let temp = try TempVault()
        let tasks = try temp.vault().allTasks()
        let found = TaskPicker.candidates(from: tasks, today: date("2026-11-23"), query: "proj ログイン")
        #expect(found.map(\.task.title) == ["10:00 - 11:30 集中 PROJ-123 ログイン修正", "PROJ-123 ログイン修正"])
    }

    @Test func dueChecks() {
        let now = TempVault.fixedNow
        let checks = ["t1": now - 60, "t2": now + 60, "t3": now - 1, "gone": now - 60]
        #expect(dueCheckCount(checks: checks, openBlockIDs: ["t1", "t2", "t3"], now: now) == 2)
    }
}

struct StateStoreTimerTests {
    @Test func timerRoundTripKeepsOtherKeys() throws {
        let temp = try TempVault()
        let store = StateStore(vaultRoot: temp.root, timeZone: TempVault.calendar.timeZone)
        try store.setCheck(blockID: "t1", due: TempVault.fixedNow)
        let session = TimerSession(blockID: "t8f3a", path: "Projects/demo-project.md", title: "x", startedAt: TempVault.fixedNow + 12)
        try store.setTimer(session)
        #expect(try store.timer() == session)
        #expect(try store.checks() == ["t1": TempVault.fixedNow])

        try store.setTimer(nil)
        #expect(try store.timer() == nil)
        #expect(try store.checks() == ["t1": TempVault.fixedNow])
    }
}
