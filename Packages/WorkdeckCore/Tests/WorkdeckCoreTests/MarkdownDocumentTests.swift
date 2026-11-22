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

    @Test func blockIDs() throws {
        let document = try #require(MarkdownDocument(data: Data("- [ ] a ^t1\n本文 ^p-2 \nx^no\n^solo\n".utf8)))
        #expect(document.blockIDs == ["t1", "p-2", "solo"])
    }
}
