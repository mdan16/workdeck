import Foundation
import Testing
@testable import WorkdeckCore

struct InboxSaverTests {
    func saver(_ temp: TempVault, ids: [String]) -> InboxSaver {
        InboxSaver(
            vaultRoot: temp.root,
            clock: FixedClock(TempVault.fixedNow),  // 2026-11-23 09:00
            calendar: TempVault.calendar,
            idGenerator: SequenceCandidates(ids).generator
        )
    }

    @Test func savesAwaitingReplyWithCheckSlot() throws {
        let temp = try TempVault()
        let before = try temp.data("Inbox.md")
        var form = InboxForm(suggestion: .link(
            Link(label: "Teams", url: "https://teams.microsoft.com/l/message/..."), copiedAt: TempVault.fixedNow))
        form.title = "Aさん API仕様の回答確認"
        form.kind = .awaitingReply
        form.setSlotOptions(CheckSlotChoice.options(now: TempVault.fixedNow, schedule: .standard, calendar: TempVault.calendar))
        form.setFocus(.slot)
        form.step(1)  // 10:00 → 13:00

        let task = try saver(temp, ids: ["t0aa1"]).save(form)

        #expect(task.taskID == "t0aa1")
        let after = try temp.data("Inbox.md")
        #expect(after.starts(with: before))
        #expect(try temp.text("Inbox.md").hasSuffix(
            "- [ ] Aさん API仕様の回答確認 [Teams](https://teams.microsoft.com/l/message/...) #待ち ➕ 2026-11-23 🆔 t0aa1\n"))

        let due = try StateStore(vaultRoot: temp.root, timeZone: TempVault.calendar.timeZone).checkDue(taskID: "t0aa1")
        #expect(due == TempVault.calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 13)))
        #expect(try temp.text(".workdeck/state.json").contains(#""due" : "2026-11-23T13:00:00+09:00""#))
    }

    @Test func savesReplyLaterWithCheckSlot() throws {
        let temp = try TempVault()
        var form = InboxForm()
        form.title = "Bさん 見積もりに返信"
        form.kind = .replyLater
        let task = try saver(temp, ids: ["t0aa2"]).save(form)
        #expect(task.tags == ["返信"])
        let due = try StateStore(vaultRoot: temp.root, timeZone: TempVault.calendar.timeZone).checkDue(taskID: "t0aa2")
        // 9:00 の次の枠は 10:00
        #expect(due == TempVault.calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 10)))
    }

    @Test func memoDoesNotTouchState() throws {
        let temp = try TempVault()
        var form = InboxForm()
        form.title = "ログ調査"
        try saver(temp, ids: ["t0aa2"]).save(form)
        #expect(!FileManager.default.fileExists(atPath: temp.root.appending(path: StateStore.path).path))
    }

    @Test func emptyTitleWritesNothing() throws {
        let temp = try TempVault()
        let before = try temp.data("Inbox.md")
        #expect(throws: InboxFormError.emptyTitle) {
            try saver(temp, ids: ["t0aa3"]).save(InboxForm())
        }
        #expect(try temp.data("Inbox.md") == before)
    }
}

struct StateStoreTests {
    @Test func keepsUnknownKeys() throws {
        let temp = try TempVault()
        try FileManager.default.createDirectory(at: temp.root.appending(path: ".workdeck"), withIntermediateDirectories: true)
        try temp.writeExternally(StateStore.path, #"""
        {"future": {"x": [1, 2]}, "checks": {"t1111": {"due": "2026-11-22T10:00:00+09:00", "note": "keep"}}}
        """#)

        let store = StateStore(vaultRoot: temp.root, timeZone: TempVault.calendar.timeZone)
        try store.setCheck(taskID: "t2222", due: TempVault.fixedNow)
        try store.setCheck(taskID: "t1111", due: TempVault.fixedNow)

        let object = try #require(JSONSerialization.jsonObject(with: temp.data(StateStore.path)) as? [String: Any])
        #expect((object["future"] as? [String: Any])?["x"] as? [Int] == [1, 2])
        let checks = try #require(object["checks"] as? [String: [String: String]])
        #expect(checks["t1111"] == ["due": "2026-11-23T09:00:00+09:00", "note": "keep"])
        #expect(checks["t2222"] == ["due": "2026-11-23T09:00:00+09:00"])
    }

    @Test func refusesToOverwriteBrokenFile() throws {
        let temp = try TempVault()
        try FileManager.default.createDirectory(at: temp.root.appending(path: ".workdeck"), withIntermediateDirectories: true)
        try temp.writeExternally(StateStore.path, "{ broken")
        #expect(throws: StateStoreError.invalidJSON) {
            try StateStore(vaultRoot: temp.root).setCheck(taskID: "t1", due: TempVault.fixedNow)
        }
        #expect(try temp.text(StateStore.path) == "{ broken")
    }

    @Test func missingFileMeansNoCheck() throws {
        let temp = try TempVault()
        #expect(try StateStore(vaultRoot: temp.root).checkDue(taskID: "t1") == nil)
    }
}
