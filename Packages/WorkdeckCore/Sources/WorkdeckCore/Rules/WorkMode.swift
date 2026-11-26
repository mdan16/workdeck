import Foundation

/// 作業のモード。手動で切り替える。
public enum WorkMode: String, CaseIterable, Sendable {
    case normal
    case focus
    case meeting
    case closing

    public var label: String {
        switch self {
        case .normal: "通常"
        case .focus: "集中"
        case .meeting: "会議"
        case .closing: "締め"
        }
    }

    /// 時刻が来た返信確認を、このモードが終わるまで浮上させないか。
    public var holdsReplyChecks: Bool {
        self == .focus || self == .meeting
    }

    /// 集中する長さの既定（分）。
    public static let defaultFocusMinutes = 50
    /// 集中する長さの選択肢の初期値（分）。
    public static let standardFocusChoices = [15, 25, 50, 90]
    /// 集中する長さとして受け付ける範囲（分）。
    public static let focusMinutesRange = 1...600

    /// 集中する長さの選択肢を `15, 25, 50` のような文字列から読む。区切りは「,」「、」と空白。
    /// 重なりを除いて短い順に並べる。読めない値や範囲外の値があれば nil。
    public static func focusChoices(text: String) -> [Int]? {
        let parts = text.replacingOccurrences(of: "分", with: "").split { $0 == "," || $0 == "、" || $0.isWhitespace }
        var values: [Int] = []
        for part in parts {
            guard let value = Int(part), focusMinutesRange.contains(value) else { return nil }
            values.append(value)
        }
        return values.isEmpty ? nil : Array(Set(values)).sorted()
    }
}

/// 今のモード。state.json に置く。
public struct ModeState: Equatable, Sendable {
    public var mode: WorkMode
    /// そのモードにした時刻。
    public var since: Date
    /// 会議モードの会議メモ（Vault からの相対パス）。会議モードの間に選ぶ。
    public var meetingNote: String?
    /// 会議モードの会議の名前。任意。
    public var meetingTitle: String?
    /// 集中モードで集中する長さ（分）。nil なら既定の長さ。
    public var focusMinutes: Int?

    public init(mode: WorkMode, since: Date, meetingNote: String? = nil, meetingTitle: String? = nil, focusMinutes: Int? = nil) {
        self.mode = mode
        self.since = since
        self.meetingNote = meetingNote
        self.meetingTitle = meetingTitle
        self.focusMinutes = focusMinutes
    }

    /// 集中する長さ（分）。
    public var focusLength: Int {
        focusMinutes ?? WorkMode.defaultFocusMinutes
    }

    /// 集中モードの残り時間。集中モードでなければ nil。0 未満にはしない。
    public func focusRemaining(now: Date) -> TimeInterval? {
        guard mode == .focus else { return nil }
        return max(0, TimeInterval(focusLength * 60) - now.timeIntervalSince(since))
    }
}
