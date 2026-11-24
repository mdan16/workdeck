import Foundation

/// ファイル内の位置つきのタスク。
public struct LocatedTask: Equatable, Sendable {
    /// Vault からの相対パス。
    public var path: String
    /// 0 始まりの行番号。
    public var line: Int
    public var task: TaskItem
    /// 読んだときの行の文字列。ID を付けるときに、行が変わっていないかの確認に使う。
    public var rawLine: String
}

/// Obsidian の Vault 内の Markdown を読み書きする。
///
/// 書き込みは必ず、書き込みの協調の中でファイルを読み直し、対象の1行だけを書き換える。
public struct Vault: Sendable {
    public static let inboxPath = "Inbox.md"

    public let root: URL
    private let clock: any WorkdeckClock
    let calendar: Calendar
    private let idGenerator: BlockIDGenerator
    let access = CoordinatedFileAccess()

    public init(
        root: URL,
        clock: any WorkdeckClock = SystemClock(),
        calendar: Calendar = .current,
        idGenerator: BlockIDGenerator = BlockIDGenerator()
    ) {
        self.root = root.standardizedFileURL
        self.clock = clock
        self.calendar = calendar
        self.idGenerator = idGenerator
    }

    public var today: TaskDate {
        TaskDate(date: clock.now(), calendar: calendar)
    }

    // MARK: - 読む

    public func tasks(in path: String) throws -> [LocatedTask] {
        let url = try fileURL(path)
        guard let data = try access.read(url) else { throw VaultError.fileNotFound(path) }
        let document = try Self.document(data, path: path)
        return document.lines.enumerated().compactMap { index, line in
            TaskItem(line: line.content).map {
                LocatedTask(path: path, line: index, task: $0, rawLine: line.content)
            }
        }
    }

    // MARK: - 書き換える

    /// ブロックIDで1行を探し、`change` で変えた行だけを書き戻す。変更後のタスクを返す。
    @discardableResult
    public func updateTask(blockID: String, in path: String, _ change: (inout TaskItem) throws -> Void) throws -> TaskItem {
        var updated: TaskItem?
        try access.modify(try fileURL(path)) { data in
            guard let data else { throw VaultError.fileNotFound(path) }
            var document = try Self.document(data, path: path)

            let matches = document.lines.indices.filter { TaskItem(line: document.lines[$0].content)?.blockID == blockID }
            guard let index = matches.first else { throw VaultError.taskNotFound(blockID: blockID, path: path) }
            guard matches.count == 1 else { throw VaultError.duplicateBlockID(blockID, path: path) }

            var task = TaskItem(line: document.lines[index].content)!
            try change(&task)
            updated = task
            guard task.line != document.lines[index].content else { return nil }
            document.lines[index].content = task.line
            return document.data
        }
        return updated!
    }

    @discardableResult
    public func completeTask(blockID: String, in path: String) throws -> TaskItem {
        let date = today
        return try updateTask(blockID: blockID, in: path) { $0.markDone(on: date) }
    }

    /// 一覧で選んだタスクを完了にする（`done` が false なら未完了に戻す）。
    /// ブロックIDのないタスクには、先にIDを付けてから書き換える。
    @discardableResult
    public func setDone(_ located: LocatedTask, _ done: Bool) throws -> TaskItem {
        let blockID = try located.task.blockID ?? assignBlockID(to: located)
        let date = today
        return try updateTask(blockID: blockID, in: located.path) { task in
            done ? task.markDone(on: date) : task.markOpen()
        }
    }

    @discardableResult
    public func setScheduled(_ date: TaskDate?, blockID: String, in path: String) throws -> TaskItem {
        try updateTask(blockID: blockID, in: path) { $0.scheduled = date }
    }

    /// ブロックIDのないタスクに、ファイル内で重複しないIDを付ける。すでにあればそれを返す。
    ///
    /// 行番号だけでは外部の編集で別の行を指しうるため、`expected`（読んだときの行）と一致するときだけ書き換える。
    @discardableResult
    public func assignBlockID(toLine line: Int, expected: String, in path: String) throws -> String {
        var assigned: String?
        try access.modify(try fileURL(path)) { data in
            guard let data else { throw VaultError.fileNotFound(path) }
            var document = try Self.document(data, path: path)

            guard document.lines.indices.contains(line), document.lines[line].content == expected else {
                throw VaultError.lineChanged(line: line, path: path)
            }
            guard var task = TaskItem(line: expected) else { throw VaultError.notATask(line: line, path: path) }
            if let id = task.blockID {
                assigned = id
                return nil
            }

            let id = try idGenerator.generate(avoiding: document.blockIDs)
            task.setBlockID(id)
            document.lines[line].content = task.line
            assigned = id
            return document.data
        }
        return assigned!
    }

    @discardableResult
    public func assignBlockID(to task: LocatedTask) throws -> String {
        try assignBlockID(toLine: task.line, expected: task.rawLine, in: task.path)
    }

    // MARK: - 受け箱

    /// `Inbox.md` の末尾に1行足す（ファイルがなければ作る）。IDがなければ付けて、書いたタスクを返す。
    @discardableResult
    public func appendToInbox(_ task: TaskItem) throws -> TaskItem {
        var written = task
        let path = Self.inboxPath
        try access.modify(try fileURL(path)) { data in
            var document = try data.map { try Self.document($0, path: path) } ?? MarkdownDocument()
            if written.blockID == nil {
                written.setBlockID(try idGenerator.generate(avoiding: document.blockIDs))
            }
            document.append(written.line)
            return document.data
        }
        return written
    }

    // MARK: - 補助

    /// Vault の外を指すパスは受け付けない。
    func fileURL(_ path: String) throws -> URL {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw VaultError.vaultNotFound
        }
        guard !path.isEmpty, !path.hasPrefix("/") else { throw VaultError.pathOutsideVault(path) }
        let url = root.appending(path: path).standardizedFileURL
        guard url.path.hasPrefix(root.path + "/") else { throw VaultError.pathOutsideVault(path) }
        return url
    }

    static func document(_ data: Data, path: String) throws -> MarkdownDocument {
        guard let document = MarkdownDocument(data: data) else { throw VaultError.notUTF8(path) }
        return document
    }
}
