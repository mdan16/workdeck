import Foundation
import Testing
@testable import WorkdeckCore

struct IDMigrationTests {
    let tasks = """
    # 混在
    - [ ] 古いID ⏳ 2026-11-24 ^tm3rt
    - [ ] TaskForge と両方 📅 2026-12-03 🆔 muxeqkqe ^ta1b2
    - [ ] TaskForge だけ 🆔 muxeqn27
    - [ ] 自分で付けたブロックID ^abc123
    段落のブロックID ^tz9z9
    別のノートから [[tasks#^tm3rt]] を参照

    """
    let daily = """
    ## 作業時間
    - 09:00 - 09:30 [[tasks#^tm3rt|古いID]]
    - 09:30 - 10:00 [[tasks#^ta1b2|TaskForge と両方]]
    - 10:00 - 10:30 [[tasks|新しい形]] (muxeqn27)
    - 10:30 - 11:00 [[Meetings/定例|定例]] #会議

    """

    func setUp() throws -> TempVault {
        let temp = try TempVault()
        try temp.writeExternally("tasks.md", tasks)
        try temp.writeExternally("Daily/2026-11-24.md", daily)
        let store = StateStore(vaultRoot: temp.root, timeZone: TempVault.calendar.timeZone)
        try store.setCheck(taskID: "ta1b2", due: TempVault.fixedNow)
        try store.setNextStep("続き", taskID: "ta1b2")
        try store.setTodayOrder(["tm3rt", "ta1b2", "muxeqkqe"])
        try store.setTimer(TimerSession(taskID: "ta1b2", path: "tasks.md", title: "x", startedAt: TempVault.fixedNow))
        return temp
    }

    @Test func planCountsWithoutWriting() throws {
        let temp = try setUp()
        let before = try temp.text("tasks.md")
        let report = try IDMigration.plan(temp.vault())
        // tasks.md の1件と、フィクスチャの ^t8f3a などの8件
        #expect(report.converted == 1 + 8)
        #expect(report.removed == 1)
        #expect(report.workLogLines == 2)
        #expect(report.otherReferences == 1)
        #expect(report.renamed == ["ta1b2": "muxeqkqe"])
        #expect(report.files.contains("tasks.md"))
        #expect(report.files.contains("Daily/2026-11-24.md"))
        #expect(try temp.text("tasks.md") == before)
    }

    @Test func runRewritesTasksLogsAndState() throws {
        let temp = try setUp()
        let store = StateStore(vaultRoot: temp.root, timeZone: TempVault.calendar.timeZone)
        try IDMigration.run(temp.vault(), state: store)

        #expect(try temp.text("tasks.md") == """
        # 混在
        - [ ] 古いID ⏳ 2026-11-24 🆔 tm3rt
        - [ ] TaskForge と両方 📅 2026-12-03 🆔 muxeqkqe
        - [ ] TaskForge だけ 🆔 muxeqn27
        - [ ] 自分で付けたブロックID ^abc123
        段落のブロックID ^tz9z9
        別のノートから [[tasks#^tm3rt]] を参照

        """)
        #expect(try temp.text("Daily/2026-11-24.md") == """
        ## 作業時間
        - 09:00 - 09:30 [[tasks|古いID]] (tm3rt)
        - 09:30 - 10:00 [[tasks|TaskForge と両方]] (muxeqkqe)
        - 10:00 - 10:30 [[tasks|新しい形]] (muxeqn27)
        - 10:30 - 11:00 [[Meetings/定例|定例]] #会議

        """)

        #expect(try store.checks().keys.sorted() == ["muxeqkqe"])
        #expect(try store.nextSteps() == ["muxeqkqe": "続き"])
        #expect(try store.todayOrder() == ["tm3rt", "muxeqkqe"])
        #expect(try store.timer()?.taskID == "muxeqkqe")

        // もう一度実行しても何も変わらない
        #expect(try IDMigration.plan(temp.vault()).isEmpty)
    }

    @Test func fixtureTasksKeepTheirIDs() throws {
        let temp = try TempVault()
        try IDMigration.run(temp.vault(), state: StateStore(vaultRoot: temp.root))
        let tasks = try temp.vault().tasks(in: "Projects/demo-project.md")
        #expect(tasks.first?.task.line == "- [ ] PROJ-123 ログイン修正 #開発 ⏳ 2026-11-24 📅 2026-11-30 ➕ 2026-11-22 🆔 t8f3a")
        #expect(tasks.allSatisfy { $0.task.blockRef == nil })
    }

    @Test func legacyIDShape() {
        #expect(IDMigration.isLegacyID("tm3rt"))
        #expect(!IDMigration.isLegacyID("abc123"))
        #expect(!IDMigration.isLegacyID("tM3rt"))
        #expect(!IDMigration.isLegacyID("t123"))
        #expect(!IDMigration.isLegacyID("muxeqn27"))
    }
}
