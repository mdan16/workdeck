public enum TaskStatus: Hashable, Sendable {
    case open
    case done
    /// `[/]` `[-]` など、workdeck が意味を決めていない状態。文字はそのまま残す。
    case other(Character)
}

/// Obsidian Tasks 形式のタスク1行。
///
/// 読んだ行を部品のまま持ち、変更した部品だけを書き換える。
/// 何も変更しなければ `line` は元の行と完全に同じ文字列になる。
public struct TaskItem: Equatable, Sendable {
    public private(set) var indent: String
    public private(set) var marker: String
    public private(set) var statusCharacter: Character
    private var separator: String
    private var tokens: [TaskToken]

    /// タスク行でなければ nil。
    public init?(line: String) {
        guard let parts = TaskLineParser.parse(line) else { return nil }
        indent = parts.indent
        marker = parts.marker
        statusCharacter = parts.statusCharacter
        separator = parts.separator
        tokens = parts.tokens
    }

    /// 新しいタスクを作る。項目は「タイトル リンク タグ ⏳ 📅 ➕ 🆔」の順に並べる（TaskForge と同じく ID は行末）。
    public init(
        title: String,
        links: [Link] = [],
        tags: [String] = [],
        scheduled: TaskDate? = nil,
        due: TaskDate? = nil,
        created: TaskDate? = nil,
        taskID: String? = nil
    ) {
        func singleLine(_ s: String) -> String {
            s.split(whereSeparator: \.isNewline).joined(separator: " ")
        }
        var parts = [singleLine(title).trimmingWhitespace]
        parts += links.map { Link(label: singleLine($0.label), url: singleLine($0.url)).markdown }
        parts += tags.map { "#" + singleLine($0) }
        if let scheduled { parts.append("\(DateField.scheduled.signifier) \(scheduled)") }
        if let due { parts.append("\(DateField.due.signifier) \(due)") }
        if let created { parts.append("\(DateField.created.signifier) \(created)") }
        if let taskID { parts.append("🆔 " + taskID) }

        self.init(line: "- [ ] " + parts.filter { !$0.isEmpty }.joined(separator: " "))!
    }

    public var line: String {
        indent + marker + " [" + String(statusCharacter) + "]" + separator + tokens.map(\.raw).joined()
    }

    public var status: TaskStatus {
        switch statusCharacter {
        case " ": .open
        case "x", "X": .done
        default: .other(statusCharacter)
        }
    }

    public var title: String {
        tokens.compactMap { token in
            if case .text(let word) = token { word } else { nil }
        }
        .joined(separator: " ")
    }

    public var links: [Link] {
        tokens.compactMap { token in
            if case .link(let link, _) = token { link } else { nil }
        }
    }

    public var tags: [String] {
        tokens.compactMap { token in
            if case .tag(let tag, _) = token { tag } else { nil }
        }
    }

    /// タスクを特定する ID。🆔 があればそれ、なければ行末のブロックID（`^id`）。
    public var taskID: String? {
        for case .taskID(let id, _, _) in tokens { return id }
        return blockRef
    }

    /// 行末のブロックID（`^id` の `id`）。
    public var blockRef: String? {
        for case .blockRef(let id) in tokens { return id }
        return nil
    }

    public var start: TaskDate? {
        get { date(.start) }
        set { setDate(.start, newValue) }
    }

    public var scheduled: TaskDate? {
        get { date(.scheduled) }
        set { setDate(.scheduled, newValue) }
    }

    public var due: TaskDate? {
        get { date(.due) }
        set { setDate(.due, newValue) }
    }

    public var done: TaskDate? {
        get { date(.done) }
        set { setDate(.done, newValue) }
    }

    public var created: TaskDate? {
        get { date(.created) }
        set { setDate(.created, newValue) }
    }

    public func date(_ field: DateField) -> TaskDate? {
        for case .date(let f, let date, _, _) in tokens where f == field { return date }
        return nil
    }

    /// 既存の項目があれば日付の部分だけを替え、なければブロックIDの前に足す。nil なら項目を外す。
    public mutating func setDate(_ field: DateField, _ date: TaskDate?) {
        let index = tokens.firstIndex {
            if case .date(let f, _, _, _) = $0 { f == field } else { false }
        }
        switch (index, date) {
        case (let index?, let date?):
            guard case .date(_, _, let signifier, let gap) = tokens[index] else { return }
            tokens[index] = .date(field, date, signifier: signifier, gap: gap)
        case (let index?, nil):
            remove(at: index)
        case (nil, let date?):
            insert(.date(field, date, signifier: field.signifier, gap: " "), at: insertionIndex(beforeID: true))
        case (nil, nil):
            break
        }
    }

    /// 🆔 を付ける（あれば書き換える）。英数字と `-` `_` だけを受け付ける。
    /// 行末のブロックID（`^id`）があれば、その手前に入れる。
    public mutating func setID(_ id: String) {
        precondition(!id.isEmpty && id.allSatisfy(isTaskIDCharacter), "invalid task ID: \(id)")
        if let index = tokens.firstIndex(where: { if case .taskID = $0 { true } else { false } }) {
            guard case .taskID(_, let signifier, let gap) = tokens[index] else { return }
            tokens[index] = .taskID(id, signifier: signifier, gap: gap)
        } else {
            let index = tokens.firstIndex(where: { if case .blockRef = $0 { true } else { false } })
            insert(.taskID(id, signifier: "🆔", gap: " "), at: index ?? insertionIndex(beforeID: false))
        }
    }

    public mutating func markDone(on date: TaskDate) {
        statusCharacter = "x"
        setDate(.done, date)
    }

    public mutating func markOpen() {
        statusCharacter = " "
        setDate(.done, nil)
    }

    /// タグを付け替える。`old` があればその位置で `new` に替え、なければ ID の手前に `new` を足す。
    /// `new` がすでにあれば `old` を外すだけにする。
    public mutating func replaceTag(_ old: String, with new: String) {
        let oldIndex = tokens.firstIndex { if case .tag(let tag, _) = $0 { tag == old } else { false } }
        if tags.contains(new) {
            if let oldIndex { remove(at: oldIndex) }
            return
        }
        if let oldIndex {
            tokens[oldIndex] = .tag(new, raw: "#" + new)
        } else {
            insert(.tag(new, raw: "#" + new), at: insertionIndex(beforeID: true))
        }
    }

    /// タグを足す（すでにあれば何もしない）。ID の手前に入れる。
    public mutating func addTag(_ tag: String) {
        guard !tags.contains(tag) else { return }
        insert(.tag(tag, raw: "#" + tag), at: insertionIndex(beforeID: true))
    }

    /// タグを外す（なければ何もしない）。
    public mutating func removeTag(_ tag: String) {
        if let index = tokens.firstIndex(where: { if case .tag(let t, _) = $0 { t == tag } else { false } }) {
            remove(at: index)
        }
    }

    // MARK: - 部品の追加と削除

    /// 末尾の空白の手前（`beforeID` なら、さらに 🆔 とブロックIDの手前）。
    private func insertionIndex(beforeID: Bool) -> Int {
        if beforeID, let index = tokens.firstIndex(where: \.isID) {
            return index
        }
        var index = tokens.endIndex
        while index > tokens.startIndex, tokens[index - 1].isSpace {
            index -= 1
        }
        return index
    }

    /// 前後の部品と空白1つで区切って入れる。
    private mutating func insert(_ token: TaskToken, at index: Int) {
        var piece = [token]
        if index > tokens.startIndex, !tokens[index - 1].isSpace {
            piece.insert(.space(" "), at: 0)
        }
        if index < tokens.endIndex, !tokens[index].isSpace {
            piece.append(.space(" "))
        }
        tokens.insert(contentsOf: piece, at: index)
        if separator.isEmpty {
            separator = " "
        }
    }

    /// 部品と、その前（なければ後ろ）の空白を1つ外す。
    private mutating func remove(at index: Int) {
        if index > tokens.startIndex, tokens[index - 1].isSpace {
            tokens.removeSubrange((index - 1)...index)
        } else if index + 1 < tokens.endIndex, tokens[index + 1].isSpace {
            tokens.removeSubrange(index...(index + 1))
        } else {
            tokens.remove(at: index)
        }
    }
}

extension String {
    var trimmingWhitespace: String {
        String(drop { $0.isWhitespace }.reversed().drop { $0.isWhitespace }.reversed())
    }
}
