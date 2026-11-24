import Foundation
import Testing
@testable import WorkdeckCore

struct MarkdownDocumentTests {
    @Test(arguments: [
        "",
        "a",
        "a\n",
        "a\nb",
        "a\r\nb\r\n",
        "a\rb\n\r\n\n",
        "\n\n",
        "\u{FEFF}BOM付き\n",
    ])
    func roundTrip(text: String) throws {
        let data = Data(text.utf8)
        let document = try #require(MarkdownDocument(data: data))
        #expect(document.data == data)
    }

    @Test func keepsDecomposedCharacters() throws {
        // macOS のファイル名などで使われる分解済みの濁点
        let data = Data("か\u{3099}\n".utf8)
        #expect(try #require(MarkdownDocument(data: data)).data == data)
    }

    @Test func rejectsNonUTF8() {
        #expect(MarkdownDocument(data: Data([0xFF, 0xFE, 0x00])) == nil)
    }

    @Test func appendAddsMissingNewlineAndKeepsCRLF() throws {
        var document = try #require(MarkdownDocument(data: Data("a\r\nb".utf8)))
        document.append("c")
        #expect(document.data == Data("a\r\nb\r\nc\r\n".utf8))
    }

    @Test func tasksSkipCodeBlocks() throws {
        let text = """
        - [ ] 1つ目
        ```markdown
        - [ ] Ship v2 release
        ```
        - [ ] 2つ目
        ~~~~
        - [ ] チルダの中
        ~~~
        - [ ] 短い ~~~ では閉じない
        ~~~~
        > ```
        > - [ ] 引用の中のコード
        > ```
          ```js
          - [ ] リストの中のコード
          ``` まだ閉じない
          ```
        ``x`` - [ ] これは囲みではない
        - [ ] 3つ目
        ```
        - [ ] 閉じていないコードは最後まで続く
        """
        let document = try #require(MarkdownDocument(data: Data(text.utf8)))
        #expect(document.tasks.map(\.task.title) == ["1つ目", "2つ目", "3つ目"])
        #expect(document.tasks.map(\.line) == [0, 4, 18])
    }

    @Test func taskIDs() throws {
        let document = try #require(MarkdownDocument(data: Data("- [ ] a ^t1\n本文 ^p-2 \nx^no\n^solo\n".utf8)))
        #expect(document.taskIDs == ["t1", "p-2", "solo"])
    }
}
