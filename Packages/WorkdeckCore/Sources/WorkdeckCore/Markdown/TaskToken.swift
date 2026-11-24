/// Tasks の日付項目。
public enum DateField: Sendable, CaseIterable {
    case start      // 🛫
    case scheduled  // ⏳
    case due        // 📅
    case done       // ✅
    case created    // ➕

    /// 新しく書き込むときに使う絵文字。
    public var signifier: String {
        switch self {
        case .start: "🛫"
        case .scheduled: "⏳"
        case .due: "📅"
        case .done: "✅"
        case .created: "➕"
        }
    }

    /// 読むときは Obsidian Tasks が受け付ける別の絵文字も認める。
    init?(signifier: Character) {
        switch signifier.withoutVariationSelector {
        case "🛫": self = .start
        case "⏳", "⌛": self = .scheduled
        case "📅", "📆", "🗓": self = .due
        case "✅": self = .done
        case "➕": self = .created
        default: return nil
        }
    }
}

public struct Link: Hashable, Sendable {
    public var label: String
    public var url: String

    public init(label: String, url: String) {
        self.label = label
        self.url = url
    }

    var markdown: String {
        "[\(label)](\(url))"
    }
}

/// タスク行の本文を分けた部品。元の文字列を必ず持ち、そのまま並べると元の本文に戻る。
enum TaskToken: Equatable, Sendable {
    case space(String)
    case text(String)
    /// アプリが扱わない Tasks の項目（🔁 優先度など）。タイトルに含めず、そのまま残す。
    case extra(String)
    case link(Link, raw: String)
    case tag(String, raw: String)
    /// `signifier` と `gap` は元の書き方を保ち、日付を変えるときも日付の部分だけを差し替える。
    case date(DateField, TaskDate, signifier: String, gap: String)
    /// `🆔 abc123`（Obsidian Tasks の ID）。workdeck はこれでタスクを特定する。
    case taskID(String, signifier: String, gap: String)
    /// 行末の `^abc`（Obsidian のブロックID）。🆔 がないタスクは、これで特定する。
    case blockRef(String)

    var raw: String {
        switch self {
        case .space(let s), .text(let s), .extra(let s): s
        case .link(_, let raw), .tag(_, let raw): raw
        case .date(_, let date, let signifier, let gap): signifier + gap + date.description
        case .taskID(let id, let signifier, let gap): signifier + gap + id
        case .blockRef(let id): "^" + id
        }
    }

    var isSpace: Bool {
        if case .space = self { return true }
        return false
    }

    /// 🆔 かブロックID。新しい項目はこれより前に入れ、行末に ID が来るようにする。
    var isID: Bool {
        switch self {
        case .taskID, .blockRef: true
        default: false
        }
    }
}

/// 🆔 の後ろに書ける文字（Obsidian Tasks と同じ）。
func isTaskIDCharacter(_ c: Character) -> Bool {
    c.isASCII && (c.isLetter || c.isNumber || c == "-" || c == "_")
}

extension Character {
    var isTaskIDSignifier: Bool {
        withoutVariationSelector == "🆔"
    }

    var withoutVariationSelector: Character {
        let scalars = unicodeScalars.filter { $0 != "\u{FE0F}" }
        return scalars.isEmpty ? self : Character(String(String.UnicodeScalarView(scalars)))
    }

    /// Tasks の項目のうち、workdeck が中身を解釈しないもの。🛫 は日付として読めなかったときだけ、ここで残す。
    var isOtherTasksSignifier: Bool {
        ["🔺", "⏫", "🔼", "🔽", "⏬", "🛫", "🔁", "⛔", "🏁", "❌"]
            .contains(withoutVariationSelector)
    }
}
