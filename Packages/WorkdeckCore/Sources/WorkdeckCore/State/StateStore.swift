import Foundation

public enum StateStoreError: Error, Equatable, Sendable {
    /// 既存の state.json が読めない。上書きして消さないよう、書き込みを止める。
    case invalidJSON
}

/// 返信確認1件。
public struct ReplyCheck: Equatable, Sendable {
    public var due: Date
    /// 続けて「まだ」にした回数。
    public var postponed: Int

    public init(due: Date, postponed: Int = 0) {
        self.due = due
        self.postponed = postponed
    }
}

/// 計測中のタイマー。アプリを終了しても続けられるよう state.json に置く。
public struct TimerSession: Equatable, Sendable {
    public var taskID: String
    /// タスクがあるノートの、Vault からの相対パス。
    public var path: String
    public var title: String
    public var startedAt: Date

    public init(taskID: String, path: String, title: String, startedAt: Date) {
        self.taskID = taskID
        self.path = path
        self.title = title
        self.startedAt = startedAt
    }
}

/// Vault 内の `.workdeck/state.json`。アプリ専用の情報をブロックIDと結びつけて保存する。
///
/// 書き込むときは読み直してから必要な項目だけを変え、知らない項目は残す。
///
/// ```json
/// {
///   "checks": { "t9c21": { "due": "2026-11-23T13:00:00+09:00" } },
///   "timer": { "taskID": "t8f3a", "path": "Projects/demo.md", "title": "…", "startedAt": "…" }
/// }
/// ```
public struct StateStore: Sendable {
    public static let path = ".workdeck/state.json"

    public let url: URL
    private let timeZone: TimeZone
    private let access = CoordinatedFileAccess()

    public init(vaultRoot: URL, timeZone: TimeZone = .current) {
        url = vaultRoot.standardizedFileURL.appending(path: Self.path)
        self.timeZone = timeZone
    }

    // MARK: - 確認枠

    /// 返信確認の時刻。
    public func checkDue(taskID: String) throws -> Date? {
        try checks()[taskID]
    }

    /// すべての返信確認の時刻（タスクの ID → 時刻）。
    public func checks() throws -> [String: Date] {
        try replyChecks().mapValues(\.due)
    }

    /// すべての返信確認（タスクの ID → 時刻と「まだ」の回数）。
    public func replyChecks() throws -> [String: ReplyCheck] {
        let checks = try read()["checks"] as? [String: Any] ?? [:]
        return checks.compactMapValues { value in
            guard let entry = value as? [String: Any],
                  let due = (entry["due"] as? String).flatMap({ formatter.date(from: $0) })
            else { return nil }
            return ReplyCheck(due: due, postponed: entry["postponed"] as? Int ?? 0)
        }
    }

    /// 「まだ」：次の枠へ送り、続けて「まだ」にした回数を1つ増やす。
    public func postponeCheck(taskID: String, to due: Date) throws {
        try update { root in
            var checks = root["checks"] as? [String: Any] ?? [:]
            var entry = checks[taskID] as? [String: Any] ?? [:]
            entry["due"] = formatter.string(from: due)
            entry["postponed"] = (entry["postponed"] as? Int ?? 0) + 1
            checks[taskID] = entry
            root["checks"] = checks
        }
    }

    /// 返信確認を終える。
    public func removeCheck(taskID: String) throws {
        try update { root in
            var checks = root["checks"] as? [String: Any] ?? [:]
            checks[taskID] = nil
            root["checks"] = checks
        }
    }

    /// 確認の時刻を決め直す。「まだ」の回数は数え直す。
    public func setCheck(taskID: String, due: Date) throws {
        try update { root in
            var checks = root["checks"] as? [String: Any] ?? [:]
            var entry = checks[taskID] as? [String: Any] ?? [:]
            entry["due"] = formatter.string(from: due)
            entry["postponed"] = nil
            checks[taskID] = entry
            root["checks"] = checks
        }
    }

    // MARK: - タイマー

    public func timer() throws -> TimerSession? {
        guard let entry = try read()["timer"] as? [String: Any],
              let taskID = (entry["taskID"] ?? entry["blockID"]) as? String,
              let path = entry["path"] as? String,
              let title = entry["title"] as? String,
              let startedAt = (entry["startedAt"] as? String).flatMap({ formatter.date(from: $0) })
        else { return nil }
        return TimerSession(taskID: taskID, path: path, title: title, startedAt: startedAt)
    }

    public func setTimer(_ session: TimerSession?) throws {
        try update { root in
            guard let session else {
                root["timer"] = nil
                return
            }
            var entry = root["timer"] as? [String: Any] ?? [:]
            entry["taskID"] = session.taskID
            entry["blockID"] = nil
            entry["path"] = session.path
            entry["title"] = session.title
            entry["startedAt"] = formatter.string(from: session.startedAt)
            root["timer"] = entry
        }
    }

    // MARK: - モード

    public func mode() throws -> ModeState? {
        guard let entry = try read()["mode"] as? [String: Any],
              let mode = (entry["mode"] as? String).flatMap(WorkMode.init(rawValue:)),
              let since = (entry["since"] as? String).flatMap({ formatter.date(from: $0) })
        else { return nil }
        return ModeState(
            mode: mode, since: since,
            meetingNote: entry["meetingNote"] as? String, meetingTitle: entry["meetingTitle"] as? String,
            focusMinutes: entry["focusMinutes"] as? Int)
    }

    public func setMode(_ state: ModeState) throws {
        try update { root in
            var entry = root["mode"] as? [String: Any] ?? [:]
            entry["mode"] = state.mode.rawValue
            entry["since"] = formatter.string(from: state.since)
            entry["meetingNote"] = state.meetingNote
            entry["meetingTitle"] = state.meetingTitle
            entry["focusMinutes"] = state.focusMinutes
            root["mode"] = entry
        }
    }

    // MARK: - 「今日」の並び順と「次の1手」

    /// 自分で並べた「今日」の順番（ブロックID）。
    public func todayOrder() throws -> [String] {
        try read()["todayOrder"] as? [String] ?? []
    }

    public func setTodayOrder(_ order: [String]) throws {
        try update { $0["todayOrder"] = order }
    }

    /// タスクごとの「次の1手」（ブロックID → 文）。
    public func nextSteps() throws -> [String: String] {
        try read()["nextSteps"] as? [String: String] ?? [:]
    }

    /// 空の文なら消す。
    public func setNextStep(_ text: String, taskID: String) throws {
        try update { root in
            var steps = root["nextSteps"] as? [String: Any] ?? [:]
            let trimmed = text.trimmingWhitespace
            steps[taskID] = trimmed.isEmpty ? nil : trimmed
            root["nextSteps"] = steps
        }
    }

    // MARK: - 見積もり

    /// タスクの見積もり（タスクの ID → 分）。
    public func estimates() throws -> [String: Int] {
        try read()["estimates"] as? [String: Int] ?? [:]
    }

    /// 見積もりを保存する。nil なら消す。
    public func setEstimate(_ minutes: Int?, taskID: String) throws {
        try update { root in
            var estimates = root["estimates"] as? [String: Any] ?? [:]
            estimates[taskID] = minutes
            root["estimates"] = estimates
        }
    }

    // MARK: - 読み書き

    private func read() throws -> [String: Any] {
        guard let data = try access.read(url) else { return [:] }
        return try Self.object(data)
    }

    private func update(_ change: (inout [String: Any]) throws -> Void) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try access.modify(url) { data in
            var root = try data.map(Self.object) ?? [:]
            try change(&root)
            var output = try JSONSerialization.data(
                withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            output.append(0x0A)
            return output
        }
    }

    // 秒まで持つ（タイマーの開始時刻のため）
    private var formatter: ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = timeZone
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StateStoreError.invalidJSON
        }
        return object
    }
}
