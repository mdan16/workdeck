/// 1行を `TaskItem` の部品に分ける。タスク行でなければ nil を返す。
enum TaskLineParser {
    struct Parts {
        var indent: String
        var marker: String
        var statusCharacter: Character
        var separator: String
        var tokens: [TaskToken]
    }

    static func parse(_ line: String) -> Parts? {
        var i = line.startIndex
        let end = line.endIndex

        while i < end, line[i] == " " || line[i] == "\t" {
            i = line.index(after: i)
        }
        let indent = String(line[..<i])

        let markerStart = i
        guard i < end else { return nil }
        if "-*+".contains(line[i]) {
            i = line.index(after: i)
        } else {
            while i < end, line[i].isASCII, line[i].isNumber {
                i = line.index(after: i)
            }
            guard i > markerStart, i < end, line[i] == "." || line[i] == ")" else { return nil }
            i = line.index(after: i)
        }
        let marker = String(line[markerStart..<i])

        // " [?]" を確認する
        let checkbox = line[i...].prefix(4)
        let chars = Array(checkbox)
        guard chars.count == 4, chars[0] == " ", chars[1] == "[", chars[3] == "]",
              chars[2] != "]", chars[2] != "["
        else { return nil }
        let statusCharacter = chars[2]
        i = checkbox.endIndex

        var separator = ""
        if i < end {
            guard line[i] == " " else { return nil }
            separator = " "
            i = line.index(after: i)
        }

        return Parts(
            indent: indent,
            marker: marker,
            statusCharacter: statusCharacter,
            separator: separator,
            tokens: tokenize(line[i...])
        )
    }

    static func tokenize(_ body: Substring) -> [TaskToken] {
        var tokens: [TaskToken] = []
        var i = body.startIndex
        let end = body.endIndex

        while i < end {
            if body[i].isWhitespace {
                let j = body[i...].firstIndex { !$0.isWhitespace } ?? end
                tokens.append(.space(String(body[i..<j])))
                i = j
                continue
            }

            if let (link, j) = parseLink(body, at: i) {
                tokens.append(.link(link, raw: String(body[i..<j])))
                i = j
                continue
            }

            var j = body.index(after: i)
            while j < end, !body[j].isWhitespace, parseLink(body, at: j) == nil {
                j = body.index(after: j)
            }
            let word = body[i..<j]

            if let (token, next) = parseTaskID(word: word, wordEnd: j, in: body) {
                tokens.append(token)
                i = next
                continue
            }

            if let (token, next) = parseDate(word: word, wordEnd: j, in: body) {
                tokens.append(token)
                i = next
                continue
            }

            if let tagEnd = tagEnd(in: word) {
                tokens.append(.tag(String(word[word.index(after: word.startIndex)..<tagEnd]),
                                   raw: String(word[..<tagEnd])))
                if tagEnd < word.endIndex {
                    tokens.append(.text(String(word[tagEnd...])))
                }
                i = j
                continue
            }

            tokens.append(.text(String(word)))
            i = j
        }

        markBlockRef(&tokens)
        markExtras(&tokens)
        return tokens
    }

    /// `[表示名](URL)`。URL の中の括弧は対応が取れていれば含める。
    private static func parseLink(_ s: Substring, at start: Substring.Index) -> (Link, Substring.Index)? {
        guard s[start] == "[" else { return nil }
        let labelStart = s.index(after: start)
        guard labelStart < s.endIndex, s[labelStart] != "[",
              let labelEnd = s[labelStart...].firstIndex(of: "]")
        else { return nil }
        let paren = s.index(after: labelEnd)
        guard paren < s.endIndex, s[paren] == "(" else { return nil }

        var depth = 0
        var k = s.index(after: paren)
        let urlStart = k
        while k < s.endIndex {
            let c = s[k]
            if c.isWhitespace { return nil }
            if c == "(" { depth += 1 }
            if c == ")" {
                if depth == 0 {
                    let link = Link(label: String(s[labelStart..<labelEnd]), url: String(s[urlStart..<k]))
                    return (link, s.index(after: k))
                }
                depth -= 1
            }
            k = s.index(after: k)
        }
        return nil
    }

    /// `⏳ 2026-11-24` と `⏳2026-11-24` の両方を読む。
    private static func parseDate(word: Substring, wordEnd: Substring.Index, in body: Substring) -> (TaskToken, Substring.Index)? {
        guard let first = word.first, let field = DateField(signifier: first) else { return nil }
        let rest = word.dropFirst()
        if !rest.isEmpty {
            guard let date = TaskDate(rest) else { return nil }
            return (.date(field, date, signifier: String(first), gap: ""), wordEnd)
        }

        let gapEnd = body[wordEnd...].firstIndex { !$0.isWhitespace } ?? body.endIndex
        guard gapEnd > wordEnd,
              let dateEnd = body.index(gapEnd, offsetBy: 10, limitedBy: body.endIndex),
              dateEnd == body.endIndex || body[dateEnd].isWhitespace,
              let date = TaskDate(body[gapEnd..<dateEnd])
        else { return nil }
        return (.date(field, date, signifier: String(first), gap: String(body[wordEnd..<gapEnd])), dateEnd)
    }

    /// `🆔 abc123` と `🆔abc123` の両方を読む。
    private static func parseTaskID(word: Substring, wordEnd: Substring.Index, in body: Substring) -> (TaskToken, Substring.Index)? {
        guard let first = word.first, first.isTaskIDSignifier else { return nil }
        let rest = word.dropFirst()
        if !rest.isEmpty {
            guard rest.allSatisfy(isTaskIDCharacter) else { return nil }
            return (.taskID(String(rest), signifier: String(first), gap: ""), wordEnd)
        }
        let gapEnd = body[wordEnd...].firstIndex { !$0.isWhitespace } ?? body.endIndex
        guard gapEnd > wordEnd else { return nil }
        let idEnd = body[gapEnd...].firstIndex { !isTaskIDCharacter($0) } ?? body.endIndex
        guard idEnd > gapEnd, idEnd == body.endIndex || body[idEnd].isWhitespace else { return nil }
        return (.taskID(String(body[gapEnd..<idEnd]), signifier: String(first), gap: String(body[wordEnd..<gapEnd])), idEnd)
    }

    /// `#` に続く、文字・数字・`_` `-` `/` の並び。数字だけのものはタグにしない（Obsidian と同じ）。
    private static func tagEnd(in word: Substring) -> Substring.Index? {
        guard word.first == "#" else { return nil }
        let nameStart = word.index(after: word.startIndex)
        let nameEnd = word[nameStart...].firstIndex {
            !($0.isLetter || $0.isNumber || "_-/".contains($0))
        } ?? word.endIndex
        let name = word[nameStart..<nameEnd]
        guard !name.isEmpty, !name.allSatisfy(\.isNumber) else { return nil }
        return nameEnd
    }

    /// 行末（末尾の空白を除く）の `^id` だけをブロックIDとみなす。
    private static func markBlockRef(_ tokens: inout [TaskToken]) {
        guard let last = tokens.lastIndex(where: { !$0.isSpace }),
              case .text(let word) = tokens[last],
              word.first == "^"
        else { return }
        let id = word.dropFirst()
        guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return }
        tokens[last] = .blockRef(String(id))
    }

    /// 解釈しない Tasks の項目は、次に解釈できる項目が来るまでを1まとまりとして扱う（例：`🔁 every week`）。
    private static func markExtras(_ tokens: inout [TaskToken]) {
        var inExtra = false
        for index in tokens.indices {
            switch tokens[index] {
            case .text(let word):
                if let first = word.first, first.isOtherTasksSignifier {
                    inExtra = true
                }
                if inExtra {
                    tokens[index] = .extra(word)
                }
            case .space:
                break
            default:
                inExtra = false
            }
        }
    }
}
