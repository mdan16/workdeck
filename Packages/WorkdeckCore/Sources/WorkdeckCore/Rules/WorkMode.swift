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

    /// 集中モードのカウントダウン。
    public static let focusDuration: TimeInterval = 50 * 60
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

    public init(mode: WorkMode, since: Date, meetingNote: String? = nil, meetingTitle: String? = nil) {
        self.mode = mode
        self.since = since
        self.meetingNote = meetingNote
        self.meetingTitle = meetingTitle
    }

    /// 集中モードの残り時間。集中モードでなければ nil。0 未満にはしない。
    public func focusRemaining(now: Date) -> TimeInterval? {
        guard mode == .focus else { return nil }
        return max(0, WorkMode.focusDuration - now.timeIntervalSince(since))
    }
}
