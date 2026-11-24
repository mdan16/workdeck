import Foundation

/// 以前の workdeck が付けたブロックID（`^tXXXX`）を、🆔 に移し替える。
///
/// - 🆔 のないタスク：`^tm3rt` を同じ値の `🆔 tm3rt` にする（ID は変わらない）
/// - 🆔 のあるタスク：`^tm3rt` を外し、以後は 🆔 の値で特定する（state.json も付け替える）
/// - デイリーノートの作業時間：`[[ノート#^tm3rt|タイトル]]` を `[[ノート|タイトル]] (ID)` にする
///
/// workdeck が付けた形（`t` ＋ 英小文字・数字4文字）だけを対象にし、それ以外のブロックIDには触らない。
public enum IDMigration {
    public struct Report: Equatable, Sendable {
        /// `^tXXXX` を同じ値の 🆔 にしたタスクの数。
        public var converted = 0
        /// 🆔 があったので `^tXXXX` を外したタスクの数。
        public var removed = 0
        /// 書き換えた作業時間の行の数。
        public var workLogLines = 0
        /// 書き換えないため、移し替えのあとに切れるリンク（`#^tXXXX`）の数。
        public var otherReferences = 0
        /// 書き換えるファイル（Vault からの相対パス）。
        public var files: [String] = []
        /// 古い ID → 🆔 の値（🆔 があったタスクのもの）。
        public var renamed: [String: String] = [:]

        public var isEmpty: Bool {
            converted == 0 && removed == 0 && workLogLines == 0
        }
    }

    /// workdeck が付けたブロックIDの形か。
    static func isLegacyID(_ id: String) -> Bool {
        id.count == 5 && id.first == "t" && id.dropFirst().allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber) }
    }

    /// 書き換えずに、何が変わるかを数える。
    public static func plan(_ vault: Vault) throws -> Report {
        let documents = try vault.markdownFiles().compactMap { path in
            try vault.document(at: path).map { (path, $0) }
        }
        let renamed = documents.reduce(into: [String: String]()) { $0.merge(renames(in: $1.1)) { first, _ in first } }
        var report = Report(renamed: renamed)
        for (path, document) in documents {
            var copy = document
            let counts = migrate(&copy, renamed: renamed)
            report.add(counts)
            if copy != document {
                report.files.append(path)
            }
        }
        return report
    }

    /// 移し替える。ファイルごとに書き込みの協調の中で読み直してから書き換え、最後に state.json の ID を付け替える。
    @discardableResult
    public static func run(_ vault: Vault, state: StateStore) throws -> Report {
        let planned = try plan(vault)
        var report = Report(renamed: planned.renamed)
        for path in planned.files {
            try vault.modifyDocument(at: path) { document in
                report.add(migrate(&document, renamed: planned.renamed))
            }
            report.files.append(path)
        }
        try state.renameIDs(planned.renamed)
        return report
    }

    /// 🆔 とワークデックのブロックIDの両方があるタスクの、古い ID → 🆔。
    static func renames(in document: MarkdownDocument) -> [String: String] {
        var result: [String: String] = [:]
        for line in document.lines {
            guard let task = TaskItem(line: line.content), let old = task.blockRef, isLegacyID(old),
                  let id = task.taskID, id != old
            else { continue }
            result[old] = id
        }
        return result
    }

    struct Counts {
        var converted = 0
        var removed = 0
        var workLogLines = 0
        var otherReferences = 0
    }

    /// 1つのファイルを書き換える。
    static func migrate(_ document: inout MarkdownDocument, renamed: [String: String]) -> Counts {
        var counts = Counts()
        for index in document.lines.indices {
            let content = document.lines[index].content
            if var task = TaskItem(line: content), let old = task.blockRef, isLegacyID(old) {
                if task.taskID == old {
                    task.convertBlockRefToTaskID()
                    counts.converted += 1
                } else {
                    task.removeBlockRef()
                    counts.removed += 1
                }
                document.lines[index].content = task.line
                continue
            }
            let (rewritten, changed) = rewriteWorkLog(content, renamed: renamed)
            if changed {
                document.lines[index].content = rewritten
                counts.workLogLines += 1
            }
            counts.otherReferences += legacyReferenceCount(in: rewritten)
        }
        return counts
    }

    /// `- 09:30 - 10:00 [[ノート#^tXXXX|タイトル]]` を `- 09:30 - 10:00 [[ノート|タイトル]] (ID)` にする。
    static func rewriteWorkLog(_ line: String, renamed: [String: String]) -> (String, Bool) {
        guard WorkLogEntry.timeRange(line) != nil,
              let open = line.range(of: "[["),
              let close = line.range(of: "]]", range: open.upperBound..<line.endIndex)
        else { return (line, false) }
        let inner = line[open.upperBound..<close.lowerBound]
        guard let marker = inner.range(of: "#^"),
              let bar = inner.range(of: "|", range: marker.upperBound..<inner.endIndex)
        else { return (line, false) }
        let old = String(inner[marker.upperBound..<bar.lowerBound])
        guard isLegacyID(old) else { return (line, false) }
        let note = inner[..<marker.lowerBound]
        let label = inner[bar.upperBound...]
        let id = renamed[old] ?? old
        let rewritten = line[..<open.lowerBound] + "[[\(note)|\(label)]] (\(id))" + line[close.upperBound...]
        return (String(rewritten), true)
    }

    /// 行の中の、workdeck のブロックIDへのリンク（`#^tXXXX`）の数。
    static func legacyReferenceCount(in line: String) -> Int {
        var count = 0
        var rest = line[...]
        while let marker = rest.range(of: "#^") {
            let id = rest[marker.upperBound...].prefix(5)
            if isLegacyID(String(id)) {
                count += 1
            }
            rest = rest[marker.upperBound...]
        }
        return count
    }
}

extension IDMigration.Report {
    mutating func add(_ counts: IDMigration.Counts) {
        converted += counts.converted
        removed += counts.removed
        workLogLines += counts.workLogLines
        otherReferences += counts.otherReferences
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
