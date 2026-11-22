import Foundation
import Testing
@testable import WorkdeckCore

struct RoundTripTests {
    @Test(arguments: TempVault.fixturePaths)
    func fixtureFileIsByteIdentical(path: String) throws {
        let original = try Data(contentsOf: TempVault.fixtureRoot.appending(path: path))
        var document = try #require(MarkdownDocument(data: original))
        for index in document.lines.indices {
            if let task = TaskItem(line: document.lines[index].content) {
                document.lines[index].content = task.line
            }
        }
        #expect(document.data == original)
    }

    @Test(arguments: [
        "- [ ] タイトル [Teams](https://teams.microsoft.com/l/message/...) #待ち ⏳ 2026-11-24 📅 2026-11-30 ➕ 2026-11-22 ^t8f3a",
        "- [ ]   空白が  多い   行  ",
        "- [ ]",
        "- [ ] ",
        "\t- [x] タブ ✅  2026-11-23",
        "- [ ] ⏳️ 2026-11-24 異体字セレクタ付き",
        "- [ ] [壊れた](リンク",
        "- [ ] [[ウィキリンク]] と [a](b(c)d)",
        "+ [?] 不明な状態 🔁 every day when done 🆔 abc ⛔ def",
    ])
    func lineIsIdentical(line: String) throws {
        let task = try #require(TaskItem(line: line))
        #expect(task.line == line)
    }

    @Test func changingOneFieldKeepsTheRest() throws {
        var task = try #require(TaskItem(line: "- [ ] 📅 2026-11-28  #レビュー Bさん ⏳2026-11-23 🍣 ^t2k9m"))
        task.scheduled = date("2026-11-25")
        #expect(task.line == "- [ ] 📅 2026-11-28  #レビュー Bさん ⏳2026-11-25 🍣 ^t2k9m")
    }

    @Test func addingFieldGoesBeforeBlockID() throws {
        var task = try #require(TaskItem(line: "- [ ] ログ調査 #調査 ^t1111"))
        task.scheduled = date("2026-11-24")
        #expect(task.line == "- [ ] ログ調査 #調査 ⏳ 2026-11-24 ^t1111")
    }

    @Test func addingFieldWithoutBlockIDGoesBeforeTrailingSpace() throws {
        var task = try #require(TaskItem(line: "- [ ] ログ調査  "))
        task.due = date("2026-11-30")
        #expect(task.line == "- [ ] ログ調査 📅 2026-11-30  ")
    }

    @Test func removingField() throws {
        var task = try #require(TaskItem(line: "- [ ] a ⏳ 2026-11-24 ^t1111"))
        task.scheduled = nil
        #expect(task.line == "- [ ] a ^t1111")
    }

    @Test func markDoneAndOpen() throws {
        let original = "- [ ] a #待ち ^t1111"
        var task = try #require(TaskItem(line: original))
        task.markDone(on: date("2026-11-23"))
        #expect(task.line == "- [x] a #待ち ✅ 2026-11-23 ^t1111")
        task.markOpen()
        #expect(task.line == original)
    }

    @Test func setBlockIDOnEmptyBody() throws {
        var task = try #require(TaskItem(line: "- [ ]"))
        task.setBlockID("t0000")
        #expect(task.line == "- [ ] ^t0000")
    }

    @Test func newTaskLayout() {
        let task = TaskItem(
            title: "Aさん API仕様の回答確認\n改行",
            links: [Link(label: "Teams", url: "https://teams.microsoft.com/l/message/...")],
            tags: ["待ち"],
            created: date("2026-11-23"),
            blockID: "t9c21"
        )
        #expect(task.line ==
            "- [ ] Aさん API仕様の回答確認 改行 [Teams](https://teams.microsoft.com/l/message/...) #待ち ➕ 2026-11-23 ^t9c21")
        #expect(task.title == "Aさん API仕様の回答確認 改行")
    }
}
