import Foundation

/// Markdown ファイルを行に分けたもの。改行コード、末尾の改行の有無、BOM を保持し、
/// 変更しなければ `data` は元のバイト列と一致する。
public struct MarkdownDocument: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public var content: String
        /// `"\n"` `"\r\n"` `"\r"`。最終行に改行がなければ空。
        public var terminator: String

        public init(content: String, terminator: String) {
            self.content = content
            self.terminator = terminator
        }
    }

    private static let bom = Data([0xEF, 0xBB, 0xBF])

    public var hasBOM: Bool
    public var lines: [Line]

    public init(lines: [Line] = [], hasBOM: Bool = false) {
        self.lines = lines
        self.hasBOM = hasBOM
    }

    /// UTF-8 でなければ nil。
    public init?(data: Data) {
        var body = data
        hasBOM = data.starts(with: Self.bom)
        if hasBOM {
            body = data.dropFirst(Self.bom.count)
        }
        guard let text = String(data: body, encoding: .utf8) else { return nil }

        lines = []
        var content = ""
        for character in text {
            // Swift では "\r\n" が1文字として扱われる
            if character == "\n" || character == "\r\n" || character == "\r" {
                lines.append(Line(content: content, terminator: String(character)))
                content = ""
            } else {
                content.append(character)
            }
        }
        if !content.isEmpty {
            lines.append(Line(content: content, terminator: ""))
        }
    }

    public var data: Data {
        var result = hasBOM ? Self.bom : Data()
        for line in lines {
            result.append(contentsOf: (line.content + line.terminator).utf8)
        }
        return result
    }

    /// 新しい行に使う改行コード。ファイル内で最初に見つかったものに合わせる。
    public var preferredTerminator: String {
        lines.first { !$0.terminator.isEmpty }?.terminator ?? "\n"
    }

    /// 末尾に1行足す。最終行に改行がなければ、先に改行を足す。
    public mutating func append(_ content: String) {
        let terminator = preferredTerminator
        if let last = lines.indices.last, lines[last].terminator.isEmpty {
            lines[last].terminator = terminator
        }
        lines.append(Line(content: content, terminator: terminator))
    }

    /// タスクの行（行番号と解析したタスク）。コードブロックの中の行は、タスクの形でも含めない（Obsidian Tasks と同じ）。
    public var tasks: [(line: Int, task: TaskItem)] {
        var result: [(line: Int, task: TaskItem)] = []
        var fence: (marker: Character, count: Int)?
        for (index, line) in lines.enumerated() {
            if let open = fence {
                if let close = Self.fence(line.content), close.marker == open.marker, close.count >= open.count, close.isBare {
                    fence = nil
                }
                continue
            }
            if let start = Self.fence(line.content) {
                fence = (start.marker, start.count)
                continue
            }
            if let task = TaskItem(line: line.content) {
                result.append((index, task))
            }
        }
        return result
    }

    /// ``` か ~~~ の囲み（3文字以上）。リストや引用の中でも使えるよう、先頭の空白と `>` は飛ばす。
    /// `isBare` は後ろに何もない（閉じる囲みになれる）とき。
    static func fence(_ content: String) -> (marker: Character, count: Int, isBare: Bool)? {
        let rest = content.drop { $0.isWhitespace || $0 == ">" }
        guard let marker = rest.first, marker == "`" || marker == "~" else { return nil }
        let count = rest.prefix { $0 == marker }.count
        guard count >= 3 else { return nil }
        let info = rest.dropFirst(count)
        // ``` の後ろの情報文字列に ` は書けない（CommonMark）
        if marker == "`", info.contains("`") { return nil }
        return (marker, count, info.allSatisfy(\.isWhitespace))
    }

    /// ファイル内の ID：タスクの 🆔 と、ブロックID（タスク以外の行も含む）。新しい ID はこれと重ならないようにする。
    public var taskIDs: Set<String> {
        var ids = Set<String>()
        for line in lines {
            if let id = TaskItem(line: line.content)?.taskID {
                ids.insert(id)
            }
            guard let caret = line.content.lastIndex(of: "^") else { continue }
            guard caret == line.content.startIndex || line.content[line.content.index(before: caret)].isWhitespace
            else { continue }
            let id = line.content[line.content.index(after: caret)...].trimmingWhitespaceSuffix
            if !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) {
                ids.insert(String(id))
            }
        }
        return ids
    }
}

extension Substring {
    var trimmingWhitespaceSuffix: Substring {
        var end = endIndex
        while end > startIndex, self[index(before: end)].isWhitespace {
            end = index(before: end)
        }
        return self[startIndex..<end]
    }
}
