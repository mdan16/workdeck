import Foundation

public enum DayPlanError: Error, Equatable, Sendable {
    /// その日のデイリーノートがない。こちらで作るとテンプレートが使われなくなるため、Obsidian で作ってもらう。
    case dailyNoteMissing(path: String)
}

extension Vault {
    /// その日のデイリーノートの `## 予定` を読む。ノートがなければ nil。
    public func dayPlan(on date: TaskDate, location: DailyNoteLocation) throws -> DayPlan? {
        let path = location.path(for: date)
        guard let document = try document(at: path) else { return nil }
        return DayPlan(entries: document.scheduleLines.compactMap(ScheduleEntry.parse))
    }

    /// その日のデイリーノートの `## 予定` を書き直す。読めない行は残し、ほかの部分には触らない。
    public func saveDayPlan(_ plan: DayPlan, routine: [ScheduleEntry], on date: TaskDate, location: DailyNoteLocation) throws {
        let path = location.path(for: date)
        guard try fileExists(path) else { throw DayPlanError.dailyNoteMissing(path: path) }
        let lines = plan.lines(routine: routine)
        try modifyDocument(at: path) { document in
            document.replaceSchedule(with: lines)
        }
    }

    /// 「今週の候補」（`#今週`）のタスクを今日やることにする：予定日を `date` にして `#今週` を外す。
    @discardableResult
    public func adoptThisWeek(_ task: LocatedTask, on date: TaskDate) throws -> TaskItem {
        let id = try task.task.taskID ?? assignID(to: task)
        return try updateTask(taskID: id, in: task.path) { item in
            item.scheduled = date
            item.removeTag(DisplayRules.thisWeekTag)
        }
    }
}

extension Vault {
    /// ノートを読む。なければ nil。
    func document(at path: String) throws -> MarkdownDocument? {
        guard let data = try access.read(try fileURL(path)) else { return nil }
        return try Self.document(data, path: path)
    }

    /// 書き込みの協調の中でノートを読み直し、`change` で変えてから書く。変わらなければ書かない。
    func modifyDocument(at path: String, _ change: (inout MarkdownDocument) throws -> Void) throws {
        try access.modify(try fileURL(path)) { data in
            guard let data else { throw VaultError.fileNotFound(path) }
            var document = try Self.document(data, path: path)
            let original = document
            try change(&document)
            return document == original ? nil : document.data
        }
    }
}

extension MarkdownDocument {
    /// `## 予定` の見出しの行の位置と、その区画の終わり（次の見出しか、ファイルの終わり）。
    var scheduleSection: (heading: Int, end: Int)? {
        guard let heading = lines.firstIndex(where: { $0.content[...].trimmingWhitespaceSuffix == DayPlan.heading[...] }) else {
            return nil
        }
        let end = lines[(heading + 1)...].firstIndex { $0.content.isMarkdownHeading } ?? lines.endIndex
        return (heading, end)
    }

    /// `## 予定` の区画の行（見出しは含まない）。
    var scheduleLines: [String] {
        guard let section = scheduleSection else { return [] }
        return lines[(section.heading + 1)..<section.end].map(\.content)
    }

    /// `## 予定` の中身を `entries` にする。読めない行はその後ろに残す。
    /// 見出しがなければ、`## 作業時間` の手前（なければファイルの末尾）に作る。
    mutating func replaceSchedule(with entries: [String]) {
        let terminator = preferredTerminator
        guard let section = scheduleSection else {
            let block = [DayPlan.heading] + entries + [""]
            if let work = lines.firstIndex(where: { $0.content[...].trimmingWhitespaceSuffix == WorkLogEntry.heading[...] }) {
                lines.insert(contentsOf: block.map { Line(content: $0, terminator: terminator) }, at: work)
            } else {
                if let last = lines.last, !last.content.allSatisfy(\.isWhitespace) {
                    append("")
                }
                for line in block.dropLast() {
                    append(line)
                }
            }
            return
        }

        let body = lines[(section.heading + 1)..<section.end]
        let unknown = body.map(\.content).filter { !$0.allSatisfy(\.isWhitespace) && ScheduleEntry.parse($0) == nil }
        // 区画の終わりの空行（次の見出しとの間）は1行残す
        let blankAtEnd = body.last.map { $0.content.allSatisfy(\.isWhitespace) } ?? false
        var contents = entries + unknown
        if blankAtEnd {
            contents.append("")
        }
        var replacement = contents.map { Line(content: $0, terminator: terminator) }
        let atFileEnd = section.end == lines.endIndex
        if atFileEnd, let last = lines.last, last.terminator.isEmpty {
            if replacement.isEmpty {
                lines[section.heading].terminator = ""
            } else {
                replacement[replacement.count - 1].terminator = ""
            }
        }
        if lines[section.heading].terminator.isEmpty, !replacement.isEmpty {
            lines[section.heading].terminator = terminator
        }
        lines.replaceSubrange((section.heading + 1)..<section.end, with: replacement)
    }
}
