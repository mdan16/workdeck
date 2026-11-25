import Testing
@testable import WorkdeckCore

struct TaskLineParserTests {
    @Test func parsesAllFields() throws {
        let task = try #require(TaskItem(line:
            "- [ ] タイトル [Teams](https://teams.microsoft.com/l/message/...) #待ち ⏳ 2026-11-24 📅 2026-11-30 ➕ 2026-11-22 🆔 mvq8f3ak"))
        #expect(task.status == .open)
        #expect(task.title == "タイトル")
        #expect(task.links == [Link(label: "Teams", url: "https://teams.microsoft.com/l/message/...")])
        #expect(task.tags == ["待ち"])
        #expect(task.scheduled == date("2026-11-24"))
        #expect(task.due == date("2026-11-30"))
        #expect(task.created == date("2026-11-22"))
        #expect(task.done == nil)
        #expect(task.taskID == "mvq8f3ak")
    }

    @Test func parsesDoneTask() throws {
        let task = try #require(TaskItem(line: "- [x] 終わったタスク ✅ 2026-11-23 🆔 mvq1b2cd"))
        #expect(task.status == .done)
        #expect(task.done == date("2026-11-23"))
        #expect(TaskItem(line: "- [X] 大文字")?.status == .done)
    }

    @Test func fieldOrderDoesNotMatter() throws {
        let task = try #require(TaskItem(line: "- [ ] 📅 2026-11-28 #レビュー Bさんの変更を確認 ⏳ 2026-11-23 🆔 mvq2k9mb"))
        #expect(task.title == "Bさんの変更を確認")
        #expect(task.tags == ["レビュー"])
        #expect(task.due == date("2026-11-28"))
        #expect(task.scheduled == date("2026-11-23"))
        #expect(task.taskID == "mvq2k9mb")
    }

    @Test func keepsOtherStatusCharacters() throws {
        let task = try #require(TaskItem(line: "- [/] 進行中"))
        #expect(task.status == .other("/"))
    }

    @Test func otherTasksFieldsAreNotPartOfTitle() throws {
        let task = try #require(TaskItem(line: "- [ ] 手順書の更新 🔺 🔁 every week ⏳ 2026-11-25 🆔 mvq5p0qe"))
        #expect(task.title == "手順書の更新")
        #expect(task.scheduled == date("2026-11-25"))
    }

    @Test func startDate() throws {
        let line = "- [ ] 調査 🔁 every week 🛫 2026-11-20 📅 2026-11-30 🆔 abc123"
        var task = try #require(TaskItem(line: line))
        #expect(task.title == "調査")
        #expect(task.start == date("2026-11-20"))
        #expect(task.due == date("2026-11-30"))
        #expect(task.line == line)
        task.start = date("2026-11-21")
        #expect(task.line == "- [ ] 調査 🔁 every week 🛫 2026-11-21 📅 2026-11-30 🆔 abc123")
        // 日付として読めない 🛫 は、これまでどおりタイトルに含めずに残す
        let broken = try #require(TaskItem(line: "- [ ] 調査 🛫 そのうち"))
        #expect(broken.title == "調査")
        #expect(broken.start == nil)
    }

    @Test func replaceTag() throws {
        var task = try #require(TaskItem(line: "- [ ] 返信 [Teams](https://example.com) #待ち #仕事 ➕ 2026-11-22 🆔 abc123"))
        task.replaceTag("待ち", with: "返信")
        #expect(task.line == "- [ ] 返信 [Teams](https://example.com) #返信 #仕事 ➕ 2026-11-22 🆔 abc123")
        #expect(task.title == "返信")

        // 付け替え元がなければ、ID の手前に足す
        var plain = try #require(TaskItem(line: "- [ ] メモ 🆔 abc123"))
        plain.replaceTag("返信", with: "待ち")
        #expect(plain.line == "- [ ] メモ #待ち 🆔 abc123")

        // 付け替え先がすでにあれば、元を外すだけ
        var both = try #require(TaskItem(line: "- [ ] 両方 #返信 #待ち"))
        both.replaceTag("返信", with: "待ち")
        #expect(both.line == "- [ ] 両方 #待ち")
    }

    @Test func unknownEmojiStaysInTitle() throws {
        let task = try #require(TaskItem(line: "- [ ] お店を探す 🍣 #雑務"))
        #expect(task.title == "お店を探す 🍣")
        #expect(task.tags == ["雑務"])
    }

    @Test func hashInsideURLIsNotATag() throws {
        let task = try #require(TaskItem(line: "- [ ] 見る [手順](https://wiki.example.com/page#section) https://example.com/#top"))
        #expect(task.tags.isEmpty)
        #expect(task.links.first?.url == "https://wiki.example.com/page#section")
    }

    @Test func tagRules() throws {
        let task = try #require(TaskItem(line: "- [ ] a #待ち、 #123 #v2 #a/b"))
        #expect(task.tags == ["待ち", "v2", "a/b"])
    }

    @Test func dateWithoutSpaceAndVariants() throws {
        let task = try #require(TaskItem(line: "* [ ] 別の記号 ⏳2026-11-26 🗓️ 2026-12-01"))
        #expect(task.scheduled == date("2026-11-26"))
        #expect(task.due == date("2026-12-01"))
        #expect(task.marker == "*")
    }

    @Test func invalidDateIsKeptAsText() throws {
        let task = try #require(TaskItem(line: "- [ ] 不正 ⏳ 2026-13-40"))
        #expect(task.scheduled == nil)
        #expect(task.line == "- [ ] 不正 ⏳ 2026-13-40")
    }

    @Test func taskIDOnlyAtEnd() throws {
        #expect(TaskItem(line: "- [ ] ^abc 途中")?.taskID == nil)
        #expect(TaskItem(line: "- [ ] 末尾 ^abc  ")?.taskID == "abc")
    }

    @Test func indentedCheckboxIsATask() throws {
        let task = try #require(TaskItem(line: "  - [ ] 子タスク 🆔 mvq0a0ag"))
        #expect(task.indent == "  ")
        #expect(task.title == "子タスク")
    }

    @Test(arguments: [
        "# 見出し",
        "本文",
        "",
        "- 箇条書き",
        "  - 子要素のメモ",
        "> - [ ] 引用",
        "-[ ] 空白なし",
        "- [] 空のチェック",
        "- [ ]続けて書いた",
        "1. 番号付き",
    ])
    func nonTaskLines(line: String) {
        #expect(TaskItem(line: line) == nil)
    }

    @Test func numberedTask() throws {
        let task = try #require(TaskItem(line: "1. [ ] 番号付きのタスク"))
        #expect(task.marker == "1.")
    }
}
