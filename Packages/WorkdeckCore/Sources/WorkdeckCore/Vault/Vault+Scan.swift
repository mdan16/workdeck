import Foundation

extension Vault {
    /// Vault 内の Markdown ファイルの相対パス。`.obsidian` などの隠しフォルダは含めない。
    public func markdownFiles() throws -> [String] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw VaultError.vaultNotFound
        }
        let base = root.resolvingSymlinksInPath().path + "/"
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var paths: [String] = []
        for case let url as URL in enumerator where url.pathExtension.lowercased() == "md" {
            let path = url.resolvingSymlinksInPath().path
            if path.hasPrefix(base) {
                paths.append(String(path.dropFirst(base.count)))
            }
        }
        return paths.sorted()
    }

    /// ファイルがあるか。iCloud からまだダウンロードされていないもの（`.名前.icloud`）もあるとみなす。
    public func fileExists(_ path: String) throws -> Bool {
        let url = try fileURL(path)
        let placeholder = url.deletingLastPathComponent().appending(path: "." + url.lastPathComponent + ".icloud")
        return FileManager.default.fileExists(atPath: url.path) || FileManager.default.fileExists(atPath: placeholder.path)
    }

    /// Vault 内のすべてのタスク。読めないファイルは飛ばす。
    public func allTasks() throws -> [LocatedTask] {
        try markdownFiles().flatMap { path in
            (try? tasks(in: path)) ?? []
        }
    }

    /// Vault 内のすべての Markdown ファイル。新しく更新したものから（会議メモを選ぶときの候補）。
    public func notesByModified() throws -> [String] {
        let notes = try markdownFiles().map { path -> (String, Date) in
            let modified = (try? fileURL(path).resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            return (path, modified)
        }
        return notes.sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// デイリーノートの「## 作業時間」の合計（作業と会議）。ノートがなければ 0。
    public func workLogTotals(on date: TaskDate, location: DailyNoteLocation) throws -> WorkLogTotals {
        let path = location.path(for: date)
        guard let data = try access.read(try fileURL(path)) else { return WorkLogTotals() }
        return WorkLogEntry.totals(in: try Self.document(data, path: path))
    }

    /// デイリーノートの `## 作業時間` に1行足す（ノートや見出しがなければ作る）。足したノートのパスを返す。
    @discardableResult
    public func appendWorkLog(_ entry: WorkLogEntry, location: DailyNoteLocation) throws -> String {
        try appendWorkLogLine(entry.line(calendar: calendar), on: entry.start, location: location)
    }

    /// 会議の記録を、タイマーの記録と同じ `## 作業時間` に1行足す。
    @discardableResult
    public func appendMeetingLog(_ entry: MeetingLogEntry, location: DailyNoteLocation) throws -> String {
        try appendWorkLogLine(entry.line(calendar: calendar), on: entry.start, location: location)
    }

    private func appendWorkLogLine(_ line: String, on start: Date, location: DailyNoteLocation) throws -> String {
        let path = location.path(for: TaskDate(date: start, calendar: calendar))
        let url = try fileURL(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try access.modify(url) { data in
            var document = try data.map { try Self.document($0, path: path) } ?? MarkdownDocument()
            document.insertWorkLog(line)
            return document.data
        }
        return path
    }
}

/// タイマーで計測するタスクを選ぶときの候補の並び。
public enum TaskPicker {
    /// 未完了のタスクを、予定日が今日以前のもの（古い順）→ それ以外（ファイル順）に並べ、`query` で絞り込む。
    public static func candidates(from tasks: [LocatedTask], today: TaskDate, query: String = "") -> [LocatedTask] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        let open = tasks.filter { located in
            guard located.task.status == .open || located.task.status == .other("/") else { return false }
            let title = located.task.title.lowercased()
            return words.allSatisfy { title.contains($0) }
        }
        let dueToday = open.enumerated()
            .filter { ($0.element.task.scheduled.map { $0 <= today }) ?? false }
            .sorted { ($0.element.task.scheduled!, $0.offset) < ($1.element.task.scheduled!, $1.offset) }
            .map(\.element)
        let others = open.filter { ($0.task.scheduled.map { $0 > today }) ?? true }
        return dueToday + others
    }
}
