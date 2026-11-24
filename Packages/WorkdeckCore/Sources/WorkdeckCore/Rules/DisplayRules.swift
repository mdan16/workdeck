import Foundation

/// 時刻が来た返信確認。
public struct DueCheck: Equatable, Sendable {
    public var task: LocatedTask
    public var due: Date
}

/// どのタスクをどの順で見せるか。
public enum DisplayRules {
    /// 「今日」に出す最大件数。
    public static let todayLimit = 5
    /// この日数以上前の予定日なら「◯日持ち越し」を付ける。
    public static let carryOverThreshold = 2

    static func isOpen(_ task: TaskItem) -> Bool {
        task.status == .open || task.status == .other("/")
    }

    /// 「今日」：未完了で、予定日が今日以前のもの。
    /// 自分で並べた順（`order`）を守り、並べていないものは末尾に、期限が近い順 → 予定日が古い順 → 作成日順で入れる。
    public static func today(_ tasks: [LocatedTask], today: TaskDate, order: [String]) -> [LocatedTask] {
        let candidates = tasks.filter { isOpen($0.task) && ($0.task.scheduled.map { $0 <= today } ?? false) }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })

        let ordered = candidates
            .compactMap { located in located.task.blockID.flatMap { rank[$0] }.map { (located, $0) } }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
        let unordered = candidates.enumerated()
            .filter { $0.element.task.blockID.flatMap { rank[$0] } == nil }
            .sorted { a, b in
                let x = a.element.task, y = b.element.task
                if x.due != y.due { return (x.due ?? .distantFuture) < (y.due ?? .distantFuture) }
                if x.scheduled != y.scheduled { return x.scheduled! < y.scheduled! }
                if x.created != y.created { return (x.created ?? .distantFuture) < (y.created ?? .distantFuture) }
                return a.offset < b.offset
            }
            .map(\.element)
        return ordered + unordered
    }

    /// 予定日から2日以上たっていれば、その日数。
    public static func carryOverDays(_ task: TaskItem, today: TaskDate) -> Int? {
        guard let scheduled = task.scheduled else { return nil }
        let days = today.days(since: scheduled)
        return days >= carryOverThreshold ? days : nil
    }

    /// 時刻が来た返信確認を、古い順に。
    public static func dueChecks(_ tasks: [LocatedTask], checks: [String: Date], now: Date) -> [DueCheck] {
        tasks.compactMap { located in
            guard isOpen(located.task), let id = located.task.blockID, let due = checks[id], due <= now else { return nil }
            return DueCheck(task: located, due: due)
        }
        .sorted { $0.due < $1.due }
    }

    /// `#待ち` の付いた未完了のタスク。
    public static func waiting(_ tasks: [LocatedTask]) -> [LocatedTask] {
        tasks.filter { isOpen($0.task) && $0.task.tags.contains(InboxForm.waitingTag) }
    }

    /// 受け箱（Inbox.md）の未完了のタスク。
    public static func inbox(_ tasks: [LocatedTask]) -> [LocatedTask] {
        tasks.filter { isOpen($0.task) && $0.path == Vault.inboxPath }
    }

    /// 明日の候補：予定日が明日の未完了のタスク。
    public static func tomorrow(_ tasks: [LocatedTask], today: TaskDate) -> [LocatedTask] {
        let tomorrow = today.adding(days: 1)
        return tasks.filter { isOpen($0.task) && $0.task.scheduled == tomorrow }
    }

    /// 会議の参加者に関係するタスク：参加者と同じ名前のタグが付いた未完了のタスク。大文字・小文字は区別しない。
    public static func meeting(_ tasks: [LocatedTask], participants: [String]) -> [LocatedTask] {
        let names = Set(participants.map { $0.lowercased() })
        guard !names.isEmpty else { return [] }
        return tasks.filter { located in
            isOpen(located.task) && located.task.tags.contains { names.contains($0.lowercased()) }
        }
    }

    /// 「今日」の中で1件を動かした後の並び順。表示中の順番すべてを保存する（並べていなかったものも、これで並べたことになる）。
    public static func move(_ blockID: String, by offset: Int, in current: [String]) -> [String] {
        guard let index = current.firstIndex(of: blockID) else { return current }
        let target = min(max(index + offset, 0), current.count - 1)
        var result = current
        result.remove(at: index)
        result.insert(blockID, at: target)
        return result
    }
}

extension TaskDate {
    static let distantFuture = TaskDate(year: 9999, month: 12, day: 31)!
}

extension WorkLogEntry {
    /// デイリーノートの「## 作業時間」に書いた時間の合計（`- 09:30 - 10:00 …` の行）。
    public static func totalDuration(in document: MarkdownDocument) -> TimeInterval {
        guard let heading = document.lines.firstIndex(where: { $0.content[...].trimmingWhitespaceSuffix == Self.heading[...] }) else {
            return 0
        }
        var total = 0
        for line in document.lines[(heading + 1)...] {
            if line.content.isMarkdownHeading { break }
            guard let (start, end) = timeRange(line.content) else { continue }
            total += end >= start ? end - start : end + 24 * 60 - start
        }
        return TimeInterval(total * 60)
    }

    /// `- HH:mm - HH:mm` を分にする。
    static func timeRange(_ line: String) -> (Int, Int)? {
        let parts = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
        guard parts.count >= 4, parts[0] == "-", parts[2] == "-",
              let start = minutes(parts[1]), let end = minutes(parts[3])
        else { return nil }
        return (start, end)
    }

    private static func minutes(_ text: Substring) -> Int? {
        let pieces = text.split(separator: ":")
        guard pieces.count == 2, let h = Int(pieces[0]), let m = Int(pieces[1]), (0..<24).contains(h), (0..<60).contains(m)
        else { return nil }
        return h * 60 + m
    }
}
