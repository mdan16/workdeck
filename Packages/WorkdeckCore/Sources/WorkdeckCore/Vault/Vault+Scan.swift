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

/// タイマーで計測するタスクを選ぶときの候補。
public enum TaskPicker {
    /// 未完了のタスクを、「今日」（`DisplayRules.today` と同じ順）→ それ以外（ファイル順）に並べる。
    public static func candidates(from tasks: [LocatedTask], today: TaskDate, order: [String]) -> [LocatedTask] {
        let open = tasks.filter { DisplayRules.isOpen($0.task) }
        let todays = DisplayRules.today(open, today: today, order: order)
        return todays + open.filter { !todays.contains($0) }
    }

    /// 何も入力していなければ「今日」だけを、入力したら `candidates` 全体から `query` を含むものを出す。
    public static func filter(_ candidates: [LocatedTask], today: TaskDate, query: String) -> [LocatedTask] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else {
            return candidates.filter { DisplayRules.isToday($0.task, today: today) }
        }
        return candidates.filter { located in
            let title = located.task.title.lowercased()
            return words.allSatisfy { title.contains($0) }
        }
    }
}
