import Foundation
import Testing
@testable import WorkdeckCore

struct VaultTests {
    let project = "Projects/demo-project.md"

    @Test func listsTasks() throws {
        let temp = try TempVault()
        let tasks = try temp.vault().tasks(in: project)
        #expect(tasks.map(\.task.taskID) == ["mvq8f3ak", "mvq2k9mb", "mvq1b2cd", "mvq5p0qe", nil, "mvq7r3df", nil, "mvq0a0ag"])
        #expect(tasks.first?.line == 11)
        #expect(tasks.first?.rawLine.hasPrefix("- [ ] PROJ-123") == true)
    }

    @Test func missingFile() throws {
        let temp = try TempVault()
        #expect(throws: VaultError.fileNotFound("nope.md")) {
            try temp.vault().tasks(in: "nope.md")
        }
    }

    @Test(arguments: ["../outside.md", "/etc/hosts", "Projects/../../x.md", ""])
    func rejectsPathsOutsideVault(path: String) throws {
        let temp = try TempVault()
        #expect(throws: VaultError.pathOutsideVault(path)) {
            try temp.vault().tasks(in: path)
        }
    }

    @Test func completeChangesOnlyThatLine() throws {
        let temp = try TempVault()
        let before = try temp.text(project)

        let task = try temp.vault().completeTask(taskID: "mvq8f3ak", in: project)
        #expect(task.status == .done)

        let after = try temp.text(project)
        let expected = before.replacingOccurrences(
            of: "- [ ] PROJ-123 ログイン修正 #開発 ⏳ 2026-11-24 📅 2026-11-30 ➕ 2026-11-22 🆔 mvq8f3ak",
            with: "- [x] PROJ-123 ログイン修正 #開発 ⏳ 2026-11-24 📅 2026-11-30 ➕ 2026-11-22 ✅ 2026-11-23 🆔 mvq8f3ak")
        #expect(after != before)
        #expect(after == expected)
    }

    @Test func setScheduledOnFileWithoutTrailingNewline() throws {
        let temp = try TempVault()
        let path = "Daily/2026-11-23.md"
        let before = try temp.data(path)
        let vault = temp.vault()
        let located = try #require(try vault.tasks(in: path).first)
        let id = try vault.assignID(to: located)
        try vault.setScheduled(date("2026-11-23"), taskID: id, in: path)

        let afterLines = try #require(MarkdownDocument(data: try temp.data(path))).lines
        let beforeLines = try #require(MarkdownDocument(data: before)).lines
        #expect(afterLines.count == beforeLines.count)
        for index in beforeLines.indices where index != located.line {
            #expect(afterLines[index] == beforeLines[index])
        }
        #expect(afterLines[located.line].content == "- [ ] 09:30 - 10:00 確認枠・チャット ⏳ 2026-11-23 🆔 \(id)")
        #expect(afterLines.last?.terminator == "")
    }

    @Test func unchangedTaskDoesNotRewriteFile() throws {
        let temp = try TempVault()
        let url = temp.root.appending(path: project)
        let before = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int
        try temp.vault().updateTask(taskID: "mvq8f3ak", in: project) { _ in }
        let after = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int
        #expect(before == after)
    }

    @Test func unknownTaskID() throws {
        let temp = try TempVault()
        #expect(throws: VaultError.taskNotFound(taskID: "tzzzz", path: project)) {
            try temp.vault().completeTask(taskID: "tzzzz", in: project)
        }
    }

    @Test func taskInCodeBlockIsNotUpdated() throws {
        let temp = try TempVault()
        try temp.writeExternally("code.md", "```\n- [ ] 例 🆔 abc123\n```\n- [ ] 本物 🆔 abc123\n")
        let vault = temp.vault()
        #expect(try vault.tasks(in: "code.md").map(\.task.title) == ["本物"])
        // コードブロックの中は数えないので、ID の重複にもならない
        try vault.completeTask(taskID: "abc123", in: "code.md")
        #expect(try temp.text("code.md") == "```\n- [ ] 例 🆔 abc123\n```\n- [x] 本物 ✅ 2026-11-23 🆔 abc123\n")
    }

    @Test func duplicateID() throws {
        let temp = try TempVault()
        try temp.writeExternally("dup.md", "- [ ] a ^t1111\n- [ ] b ^t1111\n")
        #expect(throws: VaultError.duplicateID("t1111", path: "dup.md")) {
            try temp.vault().completeTask(taskID: "t1111", in: "dup.md")
        }
        #expect(try temp.text("dup.md") == "- [ ] a ^t1111\n- [ ] b ^t1111\n")
    }

    @Test func setDoneAndUndo() throws {
        let temp = try TempVault()
        let before = try temp.text(project)
        let vault = temp.vault(idGenerator: SequenceCandidates(["tdone"]).generator)
        let located = try #require(try vault.tasks(in: project).first { $0.task.taskID == nil })

        let done = try vault.setDone(located, true)
        #expect(done.status == .done)
        #expect(try temp.text(project) == before.replacingOccurrences(
            of: "- [ ] 打ち上げのお店を探す 🍣 #雑務\n",
            with: "- [x] 打ち上げのお店を探す 🍣 #雑務 ✅ 2026-11-23 🆔 tdone\n"))

        // 戻すと、🆔 だけが残る
        let reread = try #require(try vault.tasks(in: project).first { $0.task.taskID == "tdone" })
        try vault.setDone(reread, false)
        #expect(try temp.text(project) == before.replacingOccurrences(
            of: "- [ ] 打ち上げのお店を探す 🍣 #雑務\n",
            with: "- [ ] 打ち上げのお店を探す 🍣 #雑務 🆔 tdone\n"))
    }

    // MARK: - ブロックIDの付与

    @Test func assignsUniqueTaskID() throws {
        let temp = try TempVault()
        // 1つ目の候補はファイル内に既にある
        let vault = temp.vault(idGenerator: SequenceCandidates(["mvq8f3ak", "tn3w1"]).generator)
        let located = try #require(try vault.tasks(in: project).first { $0.task.taskID == nil })

        let id = try vault.assignID(to: located)
        #expect(id == "tn3w1")
        let reread = try vault.tasks(in: project)
        #expect(reread.first { $0.line == located.line }?.task.line == "- [ ] 打ち上げのお店を探す 🍣 #雑務 🆔 tn3w1")
    }

    @Test func assignIDKeepsExistingID() throws {
        let temp = try TempVault()
        let before = try temp.data(project)
        let vault = temp.vault()
        let located = try #require(try vault.tasks(in: project).first)
        #expect(try vault.assignID(to: located) == "mvq8f3ak")
        #expect(try temp.data(project) == before)
    }

    @Test func assignIDRefusesChangedLine() throws {
        let temp = try TempVault()
        let vault = temp.vault()
        let located = try #require(try vault.tasks(in: project).first { $0.task.taskID == nil })

        // 外部で行が挿入され、行番号がずれた
        let shifted = "- [ ] 外部で追加\n" + (try temp.text(project))
        try temp.writeExternally(project, shifted)

        #expect(throws: VaultError.lineChanged(line: located.line, path: project)) {
            try vault.assignID(to: located)
        }
        #expect(try temp.text(project) == shifted)
    }

    @Test func assignIDToNonTaskLine() throws {
        let temp = try TempVault()
        #expect(throws: VaultError.notATask(line: 0, path: project)) {
            try temp.vault().assignID(toLine: 0, expected: "---", in: project)
        }
    }

    // MARK: - 外部での変更

    @Test func keepsExternalChangesMadeBeforeWrite() throws {
        let temp = try TempVault()
        let vault = temp.vault()
        _ = try vault.tasks(in: project)

        // 一覧を取ったあとに、別のアプリが他の行と対象の行を書き換えた
        let external = try temp.text(project)
            .replacingOccurrences(of: "設計メモを書く", with: "設計メモを書く（外部で編集）")
            .replacingOccurrences(of: "PROJ-123 ログイン修正", with: "PROJ-123 ログイン修正と確認")
            + "- [ ] 外部で追加した行\n"
        try temp.writeExternally(project, external)

        try vault.setScheduled(date("2026-11-25"), taskID: "mvq8f3ak", in: project)

        let after = try temp.text(project)
        #expect(after == external.replacingOccurrences(
            of: "ログイン修正と確認 #開発 ⏳ 2026-11-24", with: "ログイン修正と確認 #開発 ⏳ 2026-11-25"))
    }

    @Test func taskRemovedExternallyIsNotRecreated() throws {
        let temp = try TempVault()
        let vault = temp.vault()
        _ = try vault.tasks(in: project)

        let external = try temp.text(project)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.hasSuffix("🆔 mvq8f3ak") }
            .joined(separator: "\n")
        try temp.writeExternally(project, external)

        #expect(throws: VaultError.taskNotFound(taskID: "mvq8f3ak", path: project)) {
            try vault.completeTask(taskID: "mvq8f3ak", in: project)
        }
        #expect(try temp.text(project) == external)
    }

    // MARK: - Fixtures

    @Test func fixturesAreNotModified() throws {
        let snapshot = try TempVault.fixtureSnapshot()
        do {
            let temp = try TempVault()
            let vault = temp.vault()
            try vault.completeTask(taskID: "mvq8f3ak", in: project)
            try vault.appendToInbox(TaskItem(title: "確認"))
            for located in try vault.tasks(in: "Daily/2026-11-23.md") {
                try vault.assignID(to: located)
            }
        }
        #expect(try TempVault.fixtureSnapshot() == snapshot)
    }
}
