import Foundation

/// デイリーノートの場所。Obsidian のデイリーノートの設定（`.obsidian/daily-notes.json`）に合わせる。
public struct DailyNoteLocation: Equatable, Sendable {
    public static let defaultFormat = "YYYY-MM-DD"
    static let settingsPath = ".obsidian/daily-notes.json"

    /// Vault からの相対フォルダ。空なら Vault 直下。
    public var folder: String
    /// moment.js 形式の日付の書式。
    public var format: String

    public init(folder: String = "", format: String = Self.defaultFormat) {
        self.folder = folder
        self.format = format
    }

    /// Obsidian の設定を読む。なければ既定（Vault 直下の `YYYY-MM-DD.md`）。
    public static func load(vaultRoot: URL) -> DailyNoteLocation {
        let url = vaultRoot.appending(path: settingsPath)
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return DailyNoteLocation() }
        let folder = (object["folder"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let format = (object["format"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? defaultFormat
        return DailyNoteLocation(folder: folder, format: format)
    }

    /// その日のデイリーノートの相対パス。書式に対応していない記号があれば、既定の書式を使う。
    public func path(for date: TaskDate) -> String {
        let name = Self.render(format, date) ?? Self.render(Self.defaultFormat, date)!
        let file = name.hasSuffix(".md") ? name : name + ".md"
        return folder.isEmpty ? file : folder + "/" + file
    }

    /// 対応する記号：YYYY YY MM M DD D と、`[ ]` で囲んだ文字列。それ以外の英字があれば nil。
    static func render(_ format: String, _ date: TaskDate) -> String? {
        var result = ""
        var rest = Substring(format)
        let tokens: [(String, String)] = [
            ("YYYY", String(format: "%04d", date.year)),
            ("YY", String(format: "%02d", date.year % 100)),
            ("MM", String(format: "%02d", date.month)),
            ("M", String(date.month)),
            ("DD", String(format: "%02d", date.day)),
            ("D", String(date.day)),
        ]
        outer: while let first = rest.first {
            if first == "[" {
                guard let close = rest.firstIndex(of: "]") else { return nil }
                result += rest[rest.index(after: rest.startIndex)..<close]
                rest = rest[rest.index(after: close)...]
                continue
            }
            for (token, value) in tokens where rest.hasPrefix(token) {
                result += value
                rest = rest.dropFirst(token.count)
                continue outer
            }
            if first.isLetter, first.isASCII {
                return nil
            }
            result.append(first)
            rest = rest.dropFirst()
        }
        return result
    }
}

/// タイマーの記録1件。
public struct WorkLogEntry: Equatable, Sendable {
    public static let heading = "## 作業時間"
    public static let minimumDuration: TimeInterval = 60

    public var start: Date
    public var end: Date
    public var title: String
    public var path: String
    public var blockID: String

    public init(start: Date, end: Date, title: String, path: String, blockID: String) {
        self.start = start
        self.end = end
        self.title = title
        self.path = path
        self.blockID = blockID
    }

    /// `- 09:30 - 10:00 [[Projects/demo#^t8f3a|タイトル]]`
    public func line(calendar: Calendar) -> String {
        func time(_ date: Date) -> String {
            let c = calendar.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", c.hour!, c.minute!)
        }
        let note = path.hasSuffix(".md") ? String(path.dropLast(3)) : path
        // リンクの区切りになる文字は、見た目の近い全角に置き換える
        let label = title
            .replacingOccurrences(of: "|", with: "｜")
            .replacingOccurrences(of: "[", with: "［")
            .replacingOccurrences(of: "]", with: "］")
        return "- \(time(start)) - \(time(end)) [[\(note)#^\(blockID)|\(label)]]"
    }
}

extension MarkdownDocument {
    /// `## 作業時間` の最後の行の後ろに1行入れる。見出しがなければ、末尾に見出しごと足す。
    mutating func insertWorkLog(_ line: String) {
        let heading = WorkLogEntry.heading
        guard let headingIndex = lines.firstIndex(where: { $0.content[...].trimmingWhitespaceSuffix == heading[...] }) else {
            if let last = lines.last, !last.content.allSatisfy(\.isWhitespace) {
                append("")
            }
            append(heading)
            append(line)
            return
        }

        let sectionEnd = lines[(headingIndex + 1)...].firstIndex { $0.content.isMarkdownHeading } ?? lines.endIndex
        let lastContent = lines[headingIndex..<sectionEnd].lastIndex { !$0.content.allSatisfy(\.isWhitespace) }!
        insert(line, after: lastContent)
    }

    /// `index` の行の後ろに1行入れる。改行のない最終行の後ろなら、入れた行を改行なしの最終行にする。
    mutating func insert(_ content: String, after index: Int) {
        let terminator = preferredTerminator
        if lines[index].terminator.isEmpty {
            lines[index].terminator = terminator
            lines.insert(Line(content: content, terminator: ""), at: index + 1)
        } else {
            lines.insert(Line(content: content, terminator: terminator), at: index + 1)
        }
    }
}

extension String {
    var isMarkdownHeading: Bool {
        let hashes = prefix { $0 == "#" }.count
        guard (1...6).contains(hashes) else { return false }
        let rest = dropFirst(hashes)
        return rest.isEmpty || rest.first == " " || rest.first == "\t"
    }
}
