import Foundation

/// 終業前の締めで、タスクの行き先を決める操作。どれも ID で特定した1行だけを書き換える（ID がなければ先に付ける）。
extension Vault {
    /// 予定日を変える（nil なら外す）。
    @discardableResult
    public func reschedule(_ task: LocatedTask, to date: TaskDate?) throws -> TaskItem {
        try update(task) { $0.scheduled = date }
    }

    /// 今週のどこかへ：予定日を外して `#今週` を付ける。
    @discardableResult
    public func sendToThisWeek(_ task: LocatedTask) throws -> TaskItem {
        try update(task) { item in
            item.scheduled = nil
            item.addTag(DisplayRules.thisWeekTag)
        }
    }

    /// バックログへ戻す：予定日を外す（`#今週` も外す）。
    @discardableResult
    public func sendToBacklog(_ task: LocatedTask) throws -> TaskItem {
        try update(task) { item in
            item.scheduled = nil
            item.removeTag(DisplayRules.thisWeekTag)
        }
    }

    /// タスクを別のノートの末尾へ移す。先に移す先へ足してから、元のノートの行を消す
    /// （途中で失敗しても、行がなくなることはない）。移す先のノートがなければ作る。
    public func move(_ task: LocatedTask, to path: String) throws {
        guard path != task.path else { return }
        let id = try task.task.taskID ?? assignID(to: task)
        let current = try tasks(in: task.path).first { $0.task.taskID == id }
        guard let current else { throw VaultError.taskNotFound(taskID: id, path: task.path) }
        let url = try fileURL(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try access.modify(url) { data in
            var document = try data.map { try Self.document($0, path: path) } ?? MarkdownDocument()
            document.append(current.rawLine)
            return document.data
        }
        try delete(current)
    }

    /// タスクの行を消す。
    public func delete(_ task: LocatedTask) throws {
        let id = try task.task.taskID ?? assignID(to: task)
        try modifyDocument(at: task.path) { document in
            let matches = document.lines.indices.filter { TaskItem(line: document.lines[$0].content)?.taskID == id }
            guard let index = matches.first else { throw VaultError.taskNotFound(taskID: id, path: task.path) }
            guard matches.count == 1 else { throw VaultError.duplicateID(id, path: task.path) }
            document.lines.remove(at: index)
        }
    }

    private func update(_ task: LocatedTask, _ change: (inout TaskItem) throws -> Void) throws -> TaskItem {
        let id = try task.task.taskID ?? assignID(to: task)
        return try updateTask(taskID: id, in: task.path, change)
    }
}
