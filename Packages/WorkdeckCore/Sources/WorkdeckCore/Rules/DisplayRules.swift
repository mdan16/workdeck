import Foundation

/// 時刻が来た返信確認。
public struct DueCheck: Equatable, Sendable {
    /// 「まだ」がこの回数続いたら、催促を提案する。
    public static let reminderThreshold = 2

    public var task: LocatedTask
    public var due: Date
    public var postponed: Int

    /// 催促を提案するか。
    public var suggestsReminder: Bool {
        postponed >= Self.reminderThreshold
    }

    /// 自分が返信する番（`#返信`）か。そうでなければ相手の返信待ち。
    public var isMyTurn: Bool {
        task.task.tags.contains(InboxForm.replyTag)
    }

    /// 開くチャットのリンク。
    public var chatLink: Link? {
        task.task.links.first { ChatLink.link(from: $0.url) != nil } ?? task.task.links.first
    }
}

/// どのタスクをどの順で見せるか。
public enum DisplayRules {
    /// 締めで「今週のどこかへ」にしたタスクの目印。予定日は付けず、毎朝の計画でやる日を選ぶ。
    public static let thisWeekTag = "今週"

    /// 見積もりの選択肢（分）。
    public static let estimateChoices = [30, 60, 90]

    /// 今週の候補：`#今週` の付いた未完了のタスク。
    public static func thisWeek(_ tasks: [LocatedTask]) -> [LocatedTask] {
        tasks.filter { isOpen($0.task) && $0.task.tags.contains(thisWeekTag) }
    }

    /// 「今日」に出す最大件数。
    public static let todayLimit = 5
    /// この日数以上前の予定日なら「◯日持ち越し」を付ける。
    public static let carryOverThreshold = 2

    static func isOpen(_ task: TaskItem) -> Bool {
        task.status == .open || task.status == .other("/")
    }

    /// 「今日」に入るか：未完了で、開始日 🛫・予定日 ⏳・期限 📅 のどれかが今日以前。
    static func isToday(_ task: TaskItem, today: TaskDate) -> Bool {
        isOpen(task) && [task.start, task.scheduled, task.due].contains { $0.map { $0 <= today } ?? false }
    }

    /// 「今日」：未完了で、開始日 🛫・予定日 ⏳・期限 📅 のどれかが今日以前のもの。
    /// 自分で並べた順（`order`）を守り、並べていないものは末尾に、期限が近い順 → 予定日が古い順 → 開始日が古い順 → 作成日順で入れる。
    public static func today(_ tasks: [LocatedTask], today: TaskDate, order: [String]) -> [LocatedTask] {
        let candidates = tasks.filter { isToday($0.task, today: today) }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })

        let ordered = candidates
            .compactMap { located in located.task.taskID.flatMap { rank[$0] }.map { (located, $0) } }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
        let unordered = candidates.enumerated()
            .filter { $0.element.task.taskID.flatMap { rank[$0] } == nil }
            .sorted { a, b in
                let x = a.element.task, y = b.element.task
                if x.due != y.due { return (x.due ?? .distantFuture) < (y.due ?? .distantFuture) }
                if x.scheduled != y.scheduled { return (x.scheduled ?? .distantFuture) < (y.scheduled ?? .distantFuture) }
                if x.start != y.start { return (x.start ?? .distantFuture) < (y.start ?? .distantFuture) }
                if x.created != y.created { return (x.created ?? .distantFuture) < (y.created ?? .distantFuture) }
                return a.offset < b.offset
            }
            .map(\.element)
        return ordered + unordered
    }

    /// 「今日」の行に付ける目印。期限が過ぎていれば「期限切れ◯日」、そうでなければ「◯日持ち越し」。
    public static func todayBadge(_ task: TaskItem, today: TaskDate) -> String? {
        if let days = overdueDays(task, today: today) {
            return "期限切れ\(days)日"
        }
        return carryOverDays(task, today: today).map { "\($0)日持ち越し" }
    }

    /// 期限 📅 が過ぎていれば、過ぎた日数（期限の翌日が1日）。
    public static func overdueDays(_ task: TaskItem, today: TaskDate) -> Int? {
        guard let due = task.due else { return nil }
        let days = today.days(since: due)
        return days > 0 ? days : nil
    }

    /// 予定日から2日以上たっていれば、その日数。
    public static func carryOverDays(_ task: TaskItem, today: TaskDate) -> Int? {
        guard let scheduled = task.scheduled else { return nil }
        let days = today.days(since: scheduled)
        return days >= carryOverThreshold ? days : nil
    }

    /// 時刻が来た返信確認を、古い順に。
    public static func dueChecks(_ tasks: [LocatedTask], checks: [String: ReplyCheck], now: Date) -> [DueCheck] {
        tasks.compactMap { located in
            guard isOpen(located.task), let id = located.task.taskID, let check = checks[id], check.due <= now else { return nil }
            return DueCheck(task: located, due: check.due, postponed: check.postponed)
        }
        .sorted { $0.due < $1.due }
    }

    /// 浮上させる返信確認。集中・会議モードの間は、そのモードが終わるまで待つ。
    public static func surfacedChecks(_ tasks: [LocatedTask], checks: [String: ReplyCheck], now: Date, mode: WorkMode) -> [DueCheck] {
        mode.holdsReplyChecks ? [] : dueChecks(tasks, checks: checks, now: now)
    }

    /// `#返信` の付いた未完了のタスク（自分が返信する）。
    public static func replying(_ tasks: [LocatedTask]) -> [LocatedTask] {
        tasks.filter { isOpen($0.task) && $0.task.tags.contains(InboxForm.replyTag) }
    }

    /// `#待ち` の付いた未完了のタスク。
    public static func waiting(_ tasks: [LocatedTask]) -> [LocatedTask] {
        tasks.filter { isOpen($0.task) && $0.task.tags.contains(InboxForm.waitingTag) }
    }

    /// 受け箱の未仕分け：Inbox.md の未完了のタスクのうち、予定日も、返信・待ち・今週の目印もないもの。
    /// 返信確認は確認枠で、今週のどこかは毎朝の計画で扱うので、仕分けには出さない。
    public static func inbox(_ tasks: [LocatedTask]) -> [LocatedTask] {
        let handled: Set<String> = [InboxForm.waitingTag, InboxForm.replyTag, thisWeekTag]
        return tasks.filter { located in
            isOpen(located.task) && located.path == Vault.inboxPath && located.task.scheduled == nil
                && handled.isDisjoint(with: located.task.tags)
        }
    }

    /// 明日の候補：予定日が明日の未完了のタスク。
    public static func tomorrow(_ tasks: [LocatedTask], today: TaskDate) -> [LocatedTask] {
        let tomorrow = today.adding(days: 1)
        return tasks.filter { isOpen($0.task) && $0.task.scheduled == tomorrow }
    }

    /// 「今日」の中で1件を動かした後の並び順。表示中の順番すべてを保存する（並べていなかったものも、これで並べたことになる）。
    public static func move(_ taskID: String, by offset: Int, in current: [String]) -> [String] {
        guard let index = current.firstIndex(of: taskID) else { return current }
        let target = min(max(index + offset, 0), current.count - 1)
        var result = current
        result.remove(at: index)
        result.insert(taskID, at: target)
        return result
    }
}

extension TaskDate {
    static let distantFuture = TaskDate(year: 9999, month: 12, day: 31)!
}

extension WorkLogEntry {
    /// デイリーノートの「## 作業時間」に書いた時間の合計（`- 09:30 - 10:00 …` の行）。`#会議` の行は会議に数える。
    public static func totals(in document: MarkdownDocument) -> WorkLogTotals {
        guard let heading = document.lines.firstIndex(where: { $0.content[...].trimmingWhitespaceSuffix == Self.heading[...] }) else {
            return WorkLogTotals()
        }
        var totals = WorkLogTotals()
        for line in document.lines[(heading + 1)...] {
            if line.content.isMarkdownHeading { break }
            guard let (start, end) = timeRange(line.content) else { continue }
            let minutes = end >= start ? end - start : end + 24 * 60 - start
            let isMeeting = line.content.split(whereSeparator: \.isWhitespace).contains { $0 == MeetingLogEntry.tag }
            if isMeeting {
                totals.meeting += TimeInterval(minutes * 60)
            } else {
                totals.work += TimeInterval(minutes * 60)
            }
        }
        return totals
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
