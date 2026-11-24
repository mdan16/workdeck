import Foundation
import Testing
@testable import WorkdeckCore

struct InboxTests {
    @Test func appendKeepsExistingContent() throws {
        let temp = try TempVault()
        let before = try temp.data("Inbox.md")
        let vault = temp.vault(idGenerator: SequenceCandidates(["mvq9c21h", "tabcd"]).generator)

        let task = try vault.appendToInbox(TaskItem(
            title: "Aさん API仕様の回答確認",
            links: [Link(label: "Teams", url: "https://teams.microsoft.com/l/message/...")],
            tags: ["待ち"],
            created: vault.today
        ))

        #expect(task.taskID == "tabcd")
        let after = try temp.data("Inbox.md")
        #expect(after.starts(with: before))
        #expect(String(decoding: after.dropFirst(before.count), as: UTF8.self) ==
            "- [ ] Aさん API仕様の回答確認 [Teams](https://teams.microsoft.com/l/message/...) #待ち ➕ 2026-11-23 🆔 tabcd\n")
    }

    @Test func appendKeepsGivenTaskID() throws {
        let temp = try TempVault()
        let task = try temp.vault().appendToInbox(TaskItem(title: "メモ", taskID: "tkeep"))
        #expect(task.taskID == "tkeep")
        #expect(try temp.text("Inbox.md").hasSuffix("- [ ] メモ 🆔 tkeep\n"))
    }

    @Test func createsInboxWhenMissing() throws {
        let temp = try TempVault()
        try FileManager.default.removeItem(at: temp.root.appending(path: "Inbox.md"))
        let vault = temp.vault(idGenerator: SequenceCandidates(["t0001"]).generator)

        try vault.appendToInbox(TaskItem(title: "ログ調査", scheduled: vault.today))
        #expect(try temp.text("Inbox.md") == "- [ ] ログ調査 ⏳ 2026-11-23 🆔 t0001\n")
    }

    @Test func appendToFileWithoutTrailingNewline() throws {
        let temp = try TempVault()
        try temp.writeExternally("Inbox.md", "# 受け箱\r\n\r\n- [ ] 既存 ^t1111")
        try temp.vault(idGenerator: SequenceCandidates(["t2222"]).generator)
            .appendToInbox(TaskItem(title: "新規"))
        #expect(try temp.text("Inbox.md") == "# 受け箱\r\n\r\n- [ ] 既存 ^t1111\r\n- [ ] 新規 🆔 t2222\r\n")
    }

    @Test func appendKeepsExternalChanges() throws {
        let temp = try TempVault()
        let vault = temp.vault()
        _ = try vault.tasks(in: "Inbox.md")

        let external = try temp.text("Inbox.md") + "- [ ] iPhone から追加 ^tios1\n"
        try temp.writeExternally("Inbox.md", external)

        let task = try vault.appendToInbox(TaskItem(title: "Mac から追加"))
        #expect(try temp.text("Inbox.md") == external + task.line + "\n")
    }

    @Test func repeatedAppendsDoNotCollide() throws {
        let temp = try TempVault()
        let vault = temp.vault()
        for i in 0..<20 {
            try vault.appendToInbox(TaskItem(title: "メモ\(i)"))
        }
        let ids = try vault.tasks(in: "Inbox.md").compactMap(\.task.taskID)
        #expect(Set(ids).count == ids.count)
    }
}
