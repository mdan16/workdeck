import Foundation
import Testing
@testable import WorkdeckCore

struct InboxFormTests {
    let teams = Link(label: "Teams", url: "https://teams.microsoft.com/l/message/...")
    let today = date("2026-11-23")

    @Test func focusOrderDependsOnLinkAndKind() {
        var form = InboxForm()
        #expect(form.focusOrder == [.title, .kind])
        form.kind = .awaitingReply
        #expect(form.focusOrder == [.title, .kind, .slot])
        form.kind = .replyLater
        #expect(form.focusOrder == [.title, .kind, .slot])

        form = InboxForm(suggestion: .link(teams, copiedAt: TempVault.fixedNow))
        #expect(form.focusOrder == [.title, .link, .kind])
    }

    @Test func tabCycles() {
        var form = InboxForm(suggestion: .link(teams, copiedAt: TempVault.fixedNow))
        form.moveFocus()
        #expect(form.focus == .link)
        form.moveFocus()
        #expect(form.focus == .kind)
        form.moveFocus()
        #expect(form.focus == .title)
        form.moveFocus(backward: true)
        #expect(form.focus == .kind)
    }

    @Test func arrowsChangeSelection() {
        var form = InboxForm()
        form.step(1)
        #expect(form.kind == .memo)  // タイトル欄では変わらない

        form.setFocus(.kind)
        form.step(1)
        #expect(form.kind == .replyLater)
        form.moveFocus()
        #expect(form.focus == .slot)
        form.step(-1)
        #expect(form.slot == .tomorrowMorning)
        let fifteen = CheckSlotChoice.slot(.init(hour: 15, minute: 0))
        let seventeen = CheckSlotChoice.slot(.init(hour: 17, minute: 0))
        form.setSlotOptions([fifteen, seventeen, .tomorrowMorning])
        form.step(-1)
        #expect(form.slot == seventeen)
        // 選んでいたものがなくなったら、先頭（次の枠）にする
        form.setSlotOptions([fifteen, .tomorrowMorning])
        #expect(form.slot == fifteen)
        form.setFocus(.kind)
        form.step(-2)
        #expect(form.kind == .today)
    }

    @Test func removeLinkMovesFocusBack() {
        var form = InboxForm(suggestion: .link(teams, copiedAt: TempVault.fixedNow))
        form.setFocus(.link)
        form.removeLink()
        #expect(form.link == nil)
        #expect(form.linkCopiedAt == nil)
        #expect(form.focus == .title)
    }

    @Test func titleSuggestion() {
        #expect(InboxForm(suggestion: .title("ログ調査")).title == "ログ調査")
    }

    @Test func emptyTitleIsRejected() {
        var form = InboxForm()
        form.title = "  \n "
        #expect(throws: InboxFormError.emptyTitle) { try form.makeTask(today: today) }
    }

    @Test func memoLine() throws {
        var form = InboxForm()
        form.title = " ログ調査 "
        #expect(try form.makeTask(today: today).line == "- [ ] ログ調査 ➕ 2026-11-23")
    }

    @Test func awaitingReplyLine() throws {
        var form = InboxForm(suggestion: .link(teams, copiedAt: TempVault.fixedNow))
        form.title = "Aさん API仕様の回答確認"
        form.kind = .awaitingReply
        #expect(try form.makeTask(today: today).line ==
            "- [ ] Aさん API仕様の回答確認 [Teams](https://teams.microsoft.com/l/message/...) #待ち ➕ 2026-11-23")
    }

    @Test func replyLaterLine() throws {
        var form = InboxForm(suggestion: .link(teams, copiedAt: TempVault.fixedNow))
        form.title = "Bさん 見積もりに返信"
        form.kind = .replyLater
        #expect(try form.makeTask(today: today).line ==
            "- [ ] Bさん 見積もりに返信 [Teams](https://teams.microsoft.com/l/message/...) #返信 ➕ 2026-11-23")
    }

    @Test func todayLine() throws {
        var form = InboxForm()
        form.title = "ログ調査"
        form.kind = .today
        #expect(try form.makeTask(today: today).line == "- [ ] ログ調査 ⏳ 2026-11-23 ➕ 2026-11-23")
    }
}
