import Foundation
import Testing
@testable import WorkdeckCore

/// 🆔（Obsidian Tasks・TaskForge の ID）の読み書き。
struct TaskIDFieldTests {
    @Test(arguments: [
        "- [ ] タイトル ⏳ 2026-11-24 🆔 muxeqn27",
        "- [x] 終わった ✅ 2026-10-13 🆔muxeq91t",
        "- [ ] 異体字 🆔️ muxeqed0 📅 2026-12-03",
        "- [ ] 両方 📅 2026-12-03 🆔 muxeqkqe ^tm3rt",
    ])
    func roundTrip(line: String) throws {
        let task = try #require(TaskItem(line: line))
        #expect(task.line == line)
    }

    @Test func readsTaskID() throws {
        let task = try #require(TaskItem(line: "- [ ] タイトル ⏳ 2026-11-24 🆔 muxeqn27 #tag"))
        #expect(task.taskID == "muxeqn27")
        #expect(task.title == "タイトル")
        #expect(task.tags == ["tag"])
        #expect(TaskItem(line: "- [ ] a 🆔abc_1-2")?.taskID == "abc_1-2")
    }

    @Test func taskIDWinsOverBlockRef() throws {
        let task = try #require(TaskItem(line: "- [ ] 両方 🆔 muxeqkqe ^tm3rt"))
        #expect(task.taskID == "muxeqkqe")
        #expect(task.blockRef == "tm3rt")
        #expect(TaskItem(line: "- [ ] 古い ^tm3rt")?.taskID == "tm3rt")
    }

    @Test func invalidTaskIDIsText() throws {
        let task = try #require(TaskItem(line: "- [ ] 🆔 だけ"))
        #expect(task.taskID == nil)
        #expect(task.line == "- [ ] 🆔 だけ")
    }

    @Test func newIDGoesAtTheEnd() throws {
        var task = try #require(TaskItem(line: "- [ ] タイトル ⏳ 2026-11-24  "))
        task.setID("abc12345")
        #expect(task.line == "- [ ] タイトル ⏳ 2026-11-24 🆔 abc12345  ")
        // 日付は 🆔 の手前に入る
        task.due = date("2026-11-30")
        #expect(task.line == "- [ ] タイトル ⏳ 2026-11-24 📅 2026-11-30 🆔 abc12345  ")
        task.markDone(on: date("2026-11-25"))
        #expect(task.line == "- [x] タイトル ⏳ 2026-11-24 📅 2026-11-30 ✅ 2026-11-25 🆔 abc12345  ")
    }

    @Test func setIDKeepsBlockRefAtTheEnd() throws {
        var task = try #require(TaskItem(line: "- [ ] 古い ⏳ 2026-11-24 ^tm3rt"))
        task.setID("new12345")
        #expect(task.line == "- [ ] 古い ⏳ 2026-11-24 🆔 new12345 ^tm3rt")
        task.setID("again678")
        #expect(task.line == "- [ ] 古い ⏳ 2026-11-24 🆔 again678 ^tm3rt")
    }

    @Test func convertAndRemoveBlockRef() throws {
        var converted = try #require(TaskItem(line: "- [ ] 古い ⏳ 2026-11-24 ^tm3rt"))
        converted.convertBlockRefToTaskID()
        #expect(converted.line == "- [ ] 古い ⏳ 2026-11-24 🆔 tm3rt")

        var removed = try #require(TaskItem(line: "- [ ] 両方 🆔 muxeqkqe ^tm3rt"))
        removed.removeBlockRef()
        #expect(removed.line == "- [ ] 両方 🆔 muxeqkqe")
    }

    @Test func fileIDsIncludeTaskIDs() throws {
        let document = try #require(MarkdownDocument(data: Data("- [ ] a 🆔 muxeqn27\n- [ ] b ^t1\n本文 ^p2\n".utf8)))
        #expect(document.taskIDs == ["muxeqn27", "t1", "p2"])
    }

    @Test func vaultFindsTasksByTaskID() throws {
        let temp = try TempVault()
        try temp.writeExternally("tf.md", "- [ ] TaskForge で作った ⏳ 2026-11-23 🆔 muxeqn27\n- [ ] 両方 🆔 muxeqkqe ^tm3rt\n")
        let vault = temp.vault()
        try vault.completeTask(taskID: "muxeqn27", in: "tf.md")
        // ブロックIDのほうでは見つからない（🆔 が優先）
        #expect(throws: VaultError.taskNotFound(taskID: "tm3rt", path: "tf.md")) {
            try vault.completeTask(taskID: "tm3rt", in: "tf.md")
        }
        #expect(try temp.text("tf.md") ==
            "- [x] TaskForge で作った ⏳ 2026-11-23 ✅ 2026-11-23 🆔 muxeqn27\n- [ ] 両方 🆔 muxeqkqe ^tm3rt\n")
    }
}
