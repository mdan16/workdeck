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
    public var taskID: String

    public init(start: Date, end: Date, title: String, path: String, taskID: String) {
        self.start = start
        self.end = end
        self.title = title
        self.path = path
        self.taskID = taskID
    }

    /// `- 09:30 - 10:00 [[Projects/demo|タイトル]] (muxeqn27)`
    ///
    /// 🆔 は Obsidian のリンク先に使えないため、リンクはノートまでにし、タスクは後ろの ID で特定する。
    public func line(calendar: Calendar) -> String {
        "- \(Self.timeRange(start, end, calendar)) \(link)"
    }

    /// `[[Projects/demo|タイトル]] (muxeqn27)`。`## 予定` の集中ブロックでも使う。
    public var link: String {
        "[[\(Self.linkTarget(path))|\(Self.label(title))]] (\(taskID))"
    }

    /// `[[Projects/demo|タイトル]] (muxeqn27)` を読む。パスには `.md` を付けて返す。
    public static func parseLink(_ text: String) -> (path: String, title: String, taskID: String)? {
        let text = text.trimmingWhitespace
        guard text.hasPrefix("[["),
              let close = text.range(of: "]]"),
              let bar = text.range(of: "|", range: text.index(text.startIndex, offsetBy: 2)..<close.lowerBound)
        else { return nil }
        let target = text[text.index(text.startIndex, offsetBy: 2)..<bar.lowerBound]
        let title = text[bar.upperBound..<close.lowerBound]
        let rest = text[close.upperBound...].trimmingCharacters(in: .whitespaces)
        guard rest.hasPrefix("("), rest.hasSuffix(")") else { return nil }
        let id = String(rest.dropFirst().dropLast())
        guard !target.isEmpty, !id.isEmpty, id.allSatisfy(isTaskIDCharacter) else { return nil }
        return (String(target) + ".md", String(title), id)
    }

    /// `09:30 - 10:00`
    static func timeRange(_ start: Date, _ end: Date, _ calendar: Calendar) -> String {
        func time(_ date: Date) -> String {
            let c = calendar.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", c.hour!, c.minute!)
        }
        return "\(time(start)) - \(time(end))"
    }

    static func linkTarget(_ path: String) -> String {
        path.hasSuffix(".md") ? String(path.dropLast(3)) : path
    }

    /// リンクの区切りになる文字は、見た目の近い全角に置き換える
    static func label(_ text: String) -> String {
        text
            .replacingOccurrences(of: "|", with: "｜")
            .replacingOccurrences(of: "[", with: "［")
            .replacingOccurrences(of: "]", with: "］")
    }
}

/// 会議モードの記録1件。タイマーの記録と同じ `## 作業時間` に、`#会議` を付けて書く。
public struct MeetingLogEntry: Equatable, Sendable {
    /// 会議の行の目印。工数をカレンダーから取るとき、タイマーの作業時間と区別するために使う。
    public static let tag = "#会議"

    public var start: Date
    public var end: Date
    /// 任意で付けた会議の名前。
    public var title: String?
    /// 会議メモの、Vault からの相対パス。
    public var note: String?

    public init(start: Date, end: Date, title: String? = nil, note: String? = nil) {
        self.start = start
        self.end = end
        self.title = title
        self.note = note
    }

    /// `- 10:00 - 10:45 [[Meetings/定例|会議名]] #会議`。名前がなければメモの名前、メモもなければ「会議」。
    public func line(calendar: Calendar) -> String {
        let range = WorkLogEntry.timeRange(start, end, calendar)
        let name = title.flatMap { $0.trimmingWhitespace.isEmpty ? nil : $0.trimmingWhitespace }
        guard let note else {
            return "- \(range) \(name ?? "会議") \(Self.tag)"
        }
        let target = WorkLogEntry.linkTarget(note)
        let fallback = target.split(separator: "/").last.map(String.init) ?? target
        return "- \(range) [[\(target)|\(WorkLogEntry.label(name ?? fallback))]] \(Self.tag)"
    }
}

/// デイリーノートの「## 作業時間」の合計。`#会議` の付いた行は会議として分ける。
public struct WorkLogTotals: Equatable, Sendable {
    public var work: TimeInterval
    public var meeting: TimeInterval

    public init(work: TimeInterval = 0, meeting: TimeInterval = 0) {
        self.work = work
        self.meeting = meeting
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
