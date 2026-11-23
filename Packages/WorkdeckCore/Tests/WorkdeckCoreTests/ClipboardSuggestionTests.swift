import Foundation
import Testing
@testable import WorkdeckCore

struct ClipboardSuggestionTests {
    let copied = TempVault.fixedNow

    @Test(arguments: [
        ("https://teams.microsoft.com/l/message/19:abc@thread.v2/123?context=x", "Teams"),
        ("  https://teams.microsoft.com/l/message/...\n", "Teams"),
        ("https://teams.live.com/l/message/...", "Teams"),
        ("https://teams.cloud.microsoft/l/message/...", "Teams"),
        ("https://demo-workspace.slack.com/archives/C000/p000", "Slack"),
        ("https://app.slack.com/client/T000/C000", "Slack"),
    ])
    func chatLinks(text: String, label: String) throws {
        let link = try #require(ChatLink.link(from: text))
        #expect(link.label == label)
        #expect(link.url == text.trimmingWhitespace)
    }

    @Test(arguments: [
        "https://example.com/page",
        "http://teams.microsoft.com/l/message/...",
        "https://notteams.microsoft.com.example.com/x",
        "https://fakeslack.com/x",
        "見て https://teams.microsoft.com/l/message/...",
        "teams.microsoft.com/l/message/...",
        "",
    ])
    func notChatLinks(text: String) {
        #expect(ChatLink.link(from: text) == nil)
    }

    @Test func parenthesesAreEncoded() throws {
        let link = try #require(ChatLink.link(from: "https://teams.microsoft.com/l/message/x?channelName=a(b)"))
        #expect(link.url == "https://teams.microsoft.com/l/message/x?channelName=a%28b%29")
        // 書き込んだ行から読み直しても同じリンクになる
        let task = TaskItem(title: "t", links: [link])
        #expect(TaskItem(line: task.line)?.links == [link])
    }

    @Test func recentLinkIsAttached() {
        let suggestion = ClipboardSuggestion.make(
            text: "https://teams.microsoft.com/l/message/...", copiedAt: copied, now: copied + 59)
        #expect(suggestion == .link(Link(label: "Teams", url: "https://teams.microsoft.com/l/message/..."), copiedAt: copied))
    }

    @Test func oldCopyIsIgnored() {
        #expect(ClipboardSuggestion.make(text: "https://teams.microsoft.com/l/message/...", copiedAt: copied, now: copied + 61) == nil)
        #expect(ClipboardSuggestion.make(text: "メモ", copiedAt: copied, now: copied + 61) == nil)
    }

    @Test func textBecomesTitleCandidate() {
        #expect(ClipboardSuggestion.make(text: "\n  ログを確認する \n2行目", copiedAt: copied, now: copied) == .title("ログを確認する"))
    }

    @Test func otherURLsAndBlankAreIgnored() {
        #expect(ClipboardSuggestion.make(text: "https://example.com/page", copiedAt: copied, now: copied) == nil)
        #expect(ClipboardSuggestion.make(text: " \n ", copiedAt: copied, now: copied) == nil)
    }

    @Test func agoLabel() {
        #expect(copiedAgoLabel(copiedAt: copied, now: copied + 12.7) == "12秒前にコピー")
        #expect(copiedAgoLabel(copiedAt: copied, now: copied + 75) == "1分前にコピー")
        #expect(copiedAgoLabel(copiedAt: copied, now: copied - 3) == "0秒前にコピー")
    }
}
