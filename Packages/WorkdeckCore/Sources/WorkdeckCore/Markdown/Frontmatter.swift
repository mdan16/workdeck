/// ノート先頭の YAML frontmatter から、文字列の一覧を取り出す（会議メモの参加者など）。
///
/// 対応する書き方：`key: [A, B]`、`key: A, B`、`key: A`、次の行からの `- A` の一覧。
public enum Frontmatter {
    public static func list(_ keys: [String], in document: MarkdownDocument) -> [String] {
        let lines = document.lines.map(\.content)
        guard lines.first?.trimmingWhitespace == "---",
              let end = lines.dropFirst().firstIndex(where: { $0.trimmingWhitespace == "---" })
        else { return [] }
        let body = lines[1..<end]

        for (offset, line) in zip(body.indices, body) {
            guard let colon = line.firstIndex(of: ":"), line.first?.isWhitespace == false else { continue }
            let key = String(line[..<colon]).trimmingWhitespace
            guard keys.contains(key) else { continue }
            let value = String(line[line.index(after: colon)...]).trimmingWhitespace
            if !value.isEmpty {
                let inner = value.hasPrefix("[") && value.hasSuffix("]") ? String(value.dropFirst().dropLast()) : value
                return inner.split(separator: ",").map { unquote(String($0).trimmingWhitespace) }.filter { !$0.isEmpty }
            }
            var items: [String] = []
            for next in body[(offset + 1)...] {
                let trimmed = next.trimmingWhitespace
                guard trimmed.hasPrefix("- ") else { break }
                items.append(unquote(String(trimmed.dropFirst(2)).trimmingWhitespace))
            }
            return items.filter { !$0.isEmpty }
        }
        return []
    }

    private static func unquote(_ s: String) -> String {
        var s = s
        for quote in ["\"", "'"] where s.count >= 2 && s.hasPrefix(quote) && s.hasSuffix(quote) {
            s = String(s.dropFirst().dropLast())
        }
        // [[Aさん]] のようなリンクで書いた参加者は、名前だけにする
        if s.hasPrefix("[[") && s.hasSuffix("]]") {
            s = String(s.dropFirst(2).dropLast(2))
        }
        if s.hasPrefix("#") {
            s = String(s.dropFirst())
        }
        return s
    }
}
