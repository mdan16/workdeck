import Foundation
import Testing
@testable import WorkdeckCore

struct ClosingTests {
    let inbox = "Inbox.md"
    let project = "Projects/demo-project.md"

    func task(_ temp: TempVault, _ path: String, titled title: String) throws -> LocatedTask {
        try #require(try temp.vault().tasks(in: path).first { $0.task.title == title })
    }

    @Test func unsortedInbox() throws {
        let temp = try TempVault()
        try temp.writeExternally(inbox, """
        # 受け箱
        - [ ] 未仕分け
        - [ ] 日付あり ⏳ 2026-11-24
        - [ ] 返信待ち #待ち
        - [ ] 自分が返信 #返信
        - [ ] 今週 #今週
        - [x] 済み

        """)
        let tasks = try temp.vault().tasks(in: inbox)
        #expect(DisplayRules.inbox(tasks).map(\.task.title) == ["未仕分け"])
    }

    @Test func moveToAnotherNote() throws {
        let temp = try TempVault()
        let projectBefore = try temp.text(project)
        let vault = temp.vault(idGenerator: SequenceCandidates(["move0001"]).generator)
        let memo = try task(temp, inbox, titled: "ログ調査の手順をまとめる")
        try vault.move(memo, to: project)

        #expect(try !temp.text(inbox).contains("ログ調査の手順をまとめる"))
        #expect(try temp.text(project) == projectBefore + "- [ ] ログ調査の手順をまとめる 🆔 move0001\n")
    }

    @Test func moveCreatesNote() throws {
        let temp = try TempVault()
        let memo = try task(temp, inbox, titled: "ビルド時間の短縮案")
        try temp.vault().move(memo, to: "Projects/new.md")
        #expect(try temp.text("Projects/new.md") == "- [ ] ➕ 2026-11-21 ビルド時間の短縮案 #改善 🆔 mvqq7k2j\n")
    }

    @Test func deleteRemovesOnlyThatLine() throws {
        let temp = try TempVault()
        let before = try temp.text(inbox)
        let memo = try task(temp, inbox, titled: "ビルド時間の短縮案")
        try temp.vault().delete(memo)
        #expect(try temp.text(inbox) == before.replacingOccurrences(of: memo.rawLine + "\n", with: ""))
    }

    @Test func decideWhereTodayGoes() throws {
        let temp = try TempVault()
        let vault = temp.vault()
        let login = try task(temp, project, titled: "PROJ-123 ログイン修正")
        try vault.reschedule(login, to: date("2026-11-24"))
        #expect(try task(temp, project, titled: "PROJ-123 ログイン修正").task.scheduled == date("2026-11-24"))

        let review = try task(temp, project, titled: "Bさんの変更を確認")
        try vault.sendToThisWeek(review)
        let week = try task(temp, project, titled: "Bさんの変更を確認").task
        #expect(week.scheduled == nil)
        #expect(week.tags.contains("今週"))

        let back = try task(temp, project, titled: "Bさんの変更を確認")
        try vault.sendToBacklog(back)
        let backlog = try task(temp, project, titled: "Bさんの変更を確認").task
        #expect(backlog.scheduled == nil)
        #expect(!backlog.tags.contains("今週"))
        #expect(backlog.tags == ["レビュー"])
    }
}
