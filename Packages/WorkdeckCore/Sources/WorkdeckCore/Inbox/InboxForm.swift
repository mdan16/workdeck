import Foundation

/// 受け箱に入れるタスクの種類。
public enum InboxKind: String, CaseIterable, Sendable {
    case memo
    /// 自分が返信する（`#返信`）。
    case replyLater
    /// 相手の返信を待つ（`#待ち`）。
    case awaitingReply
    case today

    public var label: String {
        switch self {
        case .memo: "ただのメモ"
        case .replyLater: "あとで返信"
        case .awaitingReply: "返信待ち"
        case .today: "今日やる"
        }
    }

    /// 確認する時刻を選ぶ種類か。
    public var hasCheck: Bool {
        self == .replyLater || self == .awaitingReply
    }
}

public enum InboxFormError: Error, Equatable, Sendable {
    case emptyTitle
}

/// 受け箱パネルの入力内容とキーボードでの移動。画面には依存しない。
public struct InboxForm: Equatable, Sendable {
    public enum Field: Hashable, Sendable {
        case title, link, kind, slot
    }

    /// 相手の返信を待っている印。
    public static let waitingTag = "待ち"
    /// 自分が返信する印。返信したら `#待ち` に付け替える。
    public static let replyTag = "返信"

    public var title = ""
    public private(set) var link: Link?
    public private(set) var linkCopiedAt: Date?
    public var kind: InboxKind = .memo
    public var slot: CheckSlotChoice = .next
    /// あとで返信・返信待ちの確認枠の選択肢（今の時刻と確認枠から作る）。
    public private(set) var slotOptions: [CheckSlotChoice] = [.next, .tomorrowMorning]
    public private(set) var focus: Field = .title

    public init() {}

    /// タイトルとリンクを入れた入力欄（返信確認から新しいタスクを作るときなど）。
    public init(title: String, link: Link?) {
        self.title = title
        self.link = link
    }

    /// クリップボードの候補を入れた、まっさらな入力欄。
    public init(suggestion: ClipboardSuggestion?) {
        switch suggestion {
        case .link(let link, let copiedAt):
            self.link = link
            linkCopiedAt = copiedAt
        case .title(let title):
            self.title = title
        case nil:
            break
        }
    }

    /// Tab で巡る順番。リンクと確認枠は、あるときだけ入る。
    public var focusOrder: [Field] {
        var order: [Field] = [.title]
        if link != nil { order.append(.link) }
        order.append(.kind)
        if kind.hasCheck { order.append(.slot) }
        return order
    }

    public mutating func moveFocus(backward: Bool = false) {
        let order = focusOrder
        let index = order.firstIndex(of: focus) ?? 0
        focus = order[(index + (backward ? order.count - 1 : 1)) % order.count]
    }

    public mutating func setFocus(_ field: Field) {
        if focusOrder.contains(field) {
            focus = field
        }
    }

    /// ← → で、選んでいる欄の選択肢を変える。
    public mutating func step(_ offset: Int) {
        switch focus {
        case .kind:
            kind = Self.stepped(kind, by: offset)
        case .slot:
            let index = slotOptions.firstIndex(of: slot) ?? 0
            let count = slotOptions.count
            slot = slotOptions[((index + offset) % count + count) % count]
        case .title, .link:
            break
        }
    }

    /// 確認枠の選択肢を入れる。選んでいたものがなければ先頭（次の枠）にする。
    public mutating func setSlotOptions(_ options: [CheckSlotChoice]) {
        guard !options.isEmpty else { return }
        slotOptions = options
        if !options.contains(slot) {
            slot = options[0]
        }
    }

    public mutating func removeLink() {
        link = nil
        linkCopiedAt = nil
        if focus == .link {
            focus = .title
        }
    }

    /// 保存する行。タイトルが空ならエラー。
    public func makeTask(today: TaskDate) throws -> TaskItem {
        let trimmed = title.trimmingWhitespace
        guard !trimmed.isEmpty else { throw InboxFormError.emptyTitle }
        return TaskItem(
            title: trimmed,
            links: link.map { [$0] } ?? [],
            tags: kind == .awaitingReply ? [Self.waitingTag] : kind == .replyLater ? [Self.replyTag] : [],
            scheduled: kind == .today ? today : nil,
            created: today
        )
    }

    private static func stepped<T: CaseIterable & Equatable>(_ value: T, by offset: Int) -> T where T.AllCases == [T] {
        let all = T.allCases
        let index = all.firstIndex(of: value)!
        return all[((index + offset) % all.count + all.count) % all.count]
    }
}
