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

    /// デイリーノートの `## 作業時間` に1行足す（ノートや見出しがなければ作る）。足したノートのパスを返す。
    @discardableResult
    public func appendWorkLog(_ entry: WorkLogEntry, location: DailyNoteLocation) throws -> String {
        let path = location.path(for: TaskDate(date: entry.start, calendar: calendar))
        let url = try fileURL(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let line = entry.line(calendar: calendar)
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
