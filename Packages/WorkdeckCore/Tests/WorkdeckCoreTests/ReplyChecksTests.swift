import Foundation
import Testing
@testable import WorkdeckCore

struct ReplyChecksTests {
    let inbox = "Inbox.md"
    /// フィクスチャの受け箱の返信確認（#待ち、Teams のリンク付き）
    let waitingID = "mvq9c21h"

    func checks(_ temp: TempVault, clock: any WorkdeckClock = FixedClock(TempVault.fixedNow)) -> ReplyChecks {
        ReplyChecks(vaultRoot: temp.root, clock: clock, calendar: TempVault.calendar)
    }

    func store(_ temp: TempVault) -> StateStore {
        StateStore(vaultRoot: temp.root, timeZone: TempVault.calendar.timeZone)
    }

    func waitingTask(_ temp: TempVault) throws -> LocatedTask {
        try #require(try temp.vault().tasks(in: inbox).first { $0.task.taskID == waitingID })
    }

    @Test func completeFinishesTaskAndCheck() throws {
        let temp = try TempVault()
        try store(temp).setCheck(taskID: waitingID, due: TempVault.fixedNow)
        try checks(temp).complete(waitingTask(temp))
        #expect(try waitingTask(temp).task.status == .done)
        #expect(try store(temp).replyChecks()[waitingID] == nil)
    }

    @Test func postponeMovesToNextSlotAndCounts() throws {
        let temp = try TempVault()
        try store(temp).setCheck(taskID: waitingID, due: TempVault.fixedNow - 3600)
        let clock = TestClock()  // 09:00
        let due = try checks(temp, clock: clock).postpone(waitingTask(temp))
        #expect(due == TempVault.calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 10)))
        #expect(try store(temp).replyChecks()[waitingID] == ReplyCheck(due: due, postponed: 1))

        clock.advance(minutes: 61)  // 10:01 → 次の確認枠（13:00）
        try checks(temp, clock: clock).postpone(waitingTask(temp))
        let check = try #require(try store(temp).replyChecks()[waitingID])
        #expect(check.postponed == 2)
        #expect(check.due == TempVault.calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 13)))
    }

    @Test func replyBackSwitchesToMyTurn() throws {
        let temp = try TempVault()
        try store(temp).setCheck(taskID: waitingID, due: TempVault.fixedNow - 3600)
        try store(temp).postponeCheck(taskID: waitingID, to: TempVault.fixedNow - 60)
        let before = try temp.text(inbox)

        try checks(temp).replyBack(waitingTask(temp))

        // タグだけを付け替え、ほかの行は変えない
        #expect(try temp.text(inbox) == before.replacingOccurrences(
            of: "回答確認 [Teams](https://teams.microsoft.com/l/message/...) #待ち ➕",
            with: "回答確認 [Teams](https://teams.microsoft.com/l/message/...) #返信 ➕"))
        // 自分の番として出したまま。「まだ」の回数は数え直す
        #expect(try store(temp).replyChecks()[waitingID] == ReplyCheck(due: TempVault.fixedNow))
        let surfaced = DisplayRules.dueChecks([try waitingTask(temp)], checks: try store(temp).replyChecks(), now: TempVault.fixedNow)
        #expect(surfaced.first?.isMyTurn == true)
    }

    @Test func sentSwitchesToTheirTurnAtNextSlot() throws {
        let temp = try TempVault()
        try checks(temp).replyBack(waitingTask(temp))
        let clock = TestClock()  // 09:00
        clock.advance(minutes: 4 * 60 + 30)  // 13:30 → 次の枠は 15:00
        let due = try checks(temp, clock: clock).sent(waitingTask(temp))

        #expect(due == TempVault.calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 15)))
        let task = try waitingTask(temp)
        #expect(task.task.tags == ["待ち"])
        #expect(try store(temp).replyChecks()[waitingID] == ReplyCheck(due: due))
        #expect(DisplayRules.dueChecks([task], checks: [waitingID: ReplyCheck(due: due)], now: due).first?.isMyTurn == false)
    }

    @Test func suggestsReminderAfterTwoPostpones() throws {
        let temp = try TempVault()
        let task = try waitingTask(temp)
        let now = TempVault.fixedNow
        let once = DisplayRules.dueChecks([task], checks: [waitingID: ReplyCheck(due: now, postponed: 1)], now: now)
        let twice = DisplayRules.dueChecks([task], checks: [waitingID: ReplyCheck(due: now, postponed: 2)], now: now)
        #expect(once.first?.suggestsReminder == false)
        #expect(twice.first?.suggestsReminder == true)
        #expect(twice.first?.chatLink?.label == "Teams")
    }

    @Test func holdsDuringFocusAndMeeting() throws {
        let temp = try TempVault()
        let task = try waitingTask(temp)
        let now = TempVault.fixedNow
        let entries = [waitingID: ReplyCheck(due: now - 60)]
        for mode in WorkMode.allCases {
            let surfaced = DisplayRules.surfacedChecks([task], checks: entries, now: now, mode: mode)
            #expect(surfaced.isEmpty == (mode == .focus || mode == .meeting), "\(mode)")
        }
    }

    @Test func followUpFormKeepsTitleAndLink() throws {
        let temp = try TempVault()
        let form = ReplyChecks.followUpForm(for: try waitingTask(temp))
        #expect(form.title == "Aさん API仕様の回答確認")
        #expect(form.link?.label == "Teams")
        #expect(form.kind == .memo)
        #expect(form.linkCopiedAt == nil)
    }

    @Test func removeKeepsOtherChecks() throws {
        let temp = try TempVault()
        try store(temp).setCheck(taskID: "a", due: TempVault.fixedNow)
        try store(temp).setCheck(taskID: "b", due: TempVault.fixedNow)
        try store(temp).removeCheck(taskID: "a")
        #expect(try store(temp).checks().keys.sorted() == ["b"])
    }
}

struct CheckSlotTextTests {
    @Test func parses() {
        #expect(CheckSlotSchedule(text: "10:00, 13:00 15:30、17:00")?.text == "10:00, 13:00, 15:30, 17:00")
        #expect(CheckSlotSchedule(text: "9：05")?.text == "9:05")
        #expect(CheckSlotSchedule(text: "17:00,10:00,10:00")?.text == "10:00, 17:00")
        #expect(CheckSlotSchedule.standard.text == "10:00, 13:00, 15:00, 17:00")
    }

    @Test(arguments: ["", "  ", "10", "25:00", "10:60", "10:00, あ"])
    func rejects(text: String) {
        #expect(CheckSlotSchedule(text: text) == nil)
    }
}
