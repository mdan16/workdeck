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
        let titles = TaskPicker.candidates(from: tasks, today: date("2026-11-23"), order: []).map(\.task.title)
        // 「今日」（期限が近い順）が先。完了済みは出ない。明日以降の予定や予定のないものは後ろ（ファイル順）
        #expect(Array(titles.prefix(2)) == ["Bさんの変更を確認", "進行中の調査"])
        #expect(!titles.contains("設計メモを書く"))
        #expect(titles.firstIndex(of: "PROJ-123 ログイン修正")! > titles.firstIndex(of: "ログ調査の手順をまとめる")!)
    }

    @Test func pickerKeepsTodayOrder() throws {
        let temp = try TempVault()
        let tasks = try temp.vault().allTasks()
        let titles = TaskPicker.candidates(from: tasks, today: date("2026-11-23"), order: ["mvq7r3df"]).map(\.task.title)
        #expect(Array(titles.prefix(2)) == ["進行中の調査", "Bさんの変更を確認"])
    }

    @Test func pickerShowsOnlyTodayWithoutQuery() throws {
        let temp = try TempVault()
        let today = date("2026-11-23")
        let candidates = TaskPicker.candidates(from: try temp.vault().allTasks(), today: today, order: [])
        #expect(TaskPicker.filter(candidates, today: today, query: "").map(\.task.title) == ["Bさんの変更を確認", "進行中の調査"])
        #expect(TaskPicker.filter(candidates, today: today, query: "  ").map(\.task.title) == ["Bさんの変更を確認", "進行中の調査"])
    }

    @Test func pickerQuerySearchesEverything() throws {
        let temp = try TempVault()
        let today = date("2026-11-23")
        let candidates = TaskPicker.candidates(from: try temp.vault().allTasks(), today: today, order: [])
        let found = TaskPicker.filter(candidates, today: today, query: "proj ログイン")
        #expect(found.map(\.task.title) == ["10:00 - 11:30 集中 PROJ-123 ログイン修正", "PROJ-123 ログイン修正"])
        // 「今日」のタスクも、入力で探せる
        #expect(TaskPicker.filter(candidates, today: today, query: "bさん").map(\.task.title) == ["Bさんの変更を確認"])
    }
}

struct StateStoreTimerTests {
    @Test func timerRoundTripKeepsOtherKeys() throws {
        let temp = try TempVault()
        let store = StateStore(vaultRoot: temp.root, timeZone: TempVault.calendar.timeZone)
        try store.setCheck(taskID: "t1", due: TempVault.fixedNow)
        let session = TimerSession(taskID: "mvq8f3ak", path: "Projects/demo-project.md", title: "x", startedAt: TempVault.fixedNow + 12)
        try store.setTimer(session)
        #expect(try store.timer() == session)
        #expect(try store.checks() == ["t1": TempVault.fixedNow])

        try store.setTimer(nil)
        #expect(try store.timer() == nil)
        #expect(try store.checks() == ["t1": TempVault.fixedNow])
    }
}
