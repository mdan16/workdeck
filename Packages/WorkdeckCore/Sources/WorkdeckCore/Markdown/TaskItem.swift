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

    /// 新しいタスクを作る。項目は「タイトル リンク タグ ⏳ 📅 ➕ ^id」の順に並べる。
    public init(
        title: String,
        links: [Link] = [],
        tags: [String] = [],
        scheduled: TaskDate? = nil,
        due: TaskDate? = nil,
        created: TaskDate? = nil,
        blockID: String? = nil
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
        if let blockID { parts.append("^" + blockID) }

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

    public var blockID: String? {
        for case .blockID(let id) in tokens { return id }
        return nil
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
            insert(.date(field, date, signifier: field.signifier, gap: " "), at: insertionIndex(beforeBlockID: true))
        case (nil, nil):
            break
        }
    }

    /// ブロックIDは英数字と `-` だけを受け付ける。
    public mutating func setBlockID(_ id: String) {
        precondition(!id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") },
                     "invalid block ID: \(id)")
        if let index = tokens.firstIndex(where: { if case .blockID = $0 { true } else { false } }) {
            tokens[index] = .blockID(id)
        } else {
            insert(.blockID(id), at: insertionIndex(beforeBlockID: false))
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

    // MARK: - 部品の追加と削除

    /// 末尾の空白の手前（`beforeBlockID` なら、さらにブロックIDの手前）。
    private func insertionIndex(beforeBlockID: Bool) -> Int {
        if beforeBlockID, let index = tokens.firstIndex(where: { if case .blockID = $0 { true } else { false } }) {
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
