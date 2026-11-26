import Foundation
import Observation
import WorkdeckCore

/// アプリの設定。Vault の場所やショートカットは UserDefaults に保存し、リポジトリには置かない。
@MainActor
@Observable
final class AppSettings {
    private enum Key {
        static let vaultPath = "vaultPath"
        static let shortcut = "inboxShortcut"
        static let showMiniWindow = "showMiniWindow"
        static let miniWindowCorner = "miniWindowCorner"
        static let focusOnShortcut = "focusOnShortcut"
        static let focusOffShortcut = "focusOffShortcut"
        static let checkSlots = "checkSlots"
        static let dayStart = "dayStartMinutes"
        static let dayEnd = "dayEndMinutes"
        static let lunchStart = "lunchStartMinutes"
        static let lunchEnd = "lunchEndMinutes"
        static let miniWindowOrigin = "miniWindowOrigin"
        static let focusChoices = "focusChoices"
        static let defaultFocusMinutes = "defaultFocusMinutes"
    }

    private let defaults: UserDefaults

    var vaultURL: URL? {
        didSet { defaults.set(vaultURL?.path, forKey: Key.vaultPath) }
    }

    var shortcut: Shortcut {
        didSet { defaults.set(try? JSONEncoder().encode(shortcut), forKey: Key.shortcut) }
    }

    var showMiniWindow: Bool {
        didSet { defaults.set(showMiniWindow, forKey: Key.showMiniWindow) }
    }

    var miniWindowCorner: MiniWindowCorner {
        didSet { defaults.set(miniWindowCorner.rawValue, forKey: Key.miniWindowCorner) }
    }

    /// 集中モードにしたときに実行する、ショートカットアプリのショートカットの名前（macOS の集中モードをオンにする）。
    var focusOnShortcut: String {
        didSet { defaults.set(focusOnShortcut, forKey: Key.focusOnShortcut) }
    }

    /// 集中モードを終えたときに実行するショートカットの名前。
    var focusOffShortcut: String {
        didSet { defaults.set(focusOffShortcut, forKey: Key.focusOffShortcut) }
    }

    /// 確認枠の時刻（`10:00, 13:00` の形）。読めなければ初期値を使う。
    var checkSlotsText: String {
        didSet { defaults.set(checkSlotsText, forKey: Key.checkSlots) }
    }

    var checkSlots: CheckSlotSchedule {
        CheckSlotSchedule(text: checkSlotsText) ?? .standard
    }

    /// 1日の時間帯（タイムラインの範囲。0時からの分）。
    var dayStartMinutes: Int {
        didSet { defaults.set(dayStartMinutes, forKey: Key.dayStart) }
    }

    var dayEndMinutes: Int {
        didSet { defaults.set(dayEndMinutes, forKey: Key.dayEnd) }
    }

    /// 昼休み（0時からの分）。始まりと終わりが同じなら昼休みなし。
    var lunchStartMinutes: Int {
        didSet { defaults.set(lunchStartMinutes, forKey: Key.lunchStart) }
    }

    var lunchEndMinutes: Int {
        didSet { defaults.set(lunchEndMinutes, forKey: Key.lunchEnd) }
    }

    var day: TimeRange {
        TimeRange(start: ClockTime(minutes: dayStartMinutes), end: ClockTime(minutes: dayEndMinutes))
    }

    var lunch: TimeRange? {
        let range = TimeRange(start: ClockTime(minutes: lunchStartMinutes), end: ClockTime(minutes: lunchEndMinutes))
        return range.minutes > 0 ? range : nil
    }

    /// ドラッグで動かした小窓の位置（画面の座標の左下）。nil なら `miniWindowCorner` の隅に置く。
    var miniWindowOrigin: CGPoint? {
        didSet {
            if let origin = miniWindowOrigin {
                defaults.set([origin.x, origin.y], forKey: Key.miniWindowOrigin)
            } else {
                defaults.removeObject(forKey: Key.miniWindowOrigin)
            }
        }
    }

    /// 集中する長さの選択肢（`15, 25, 50, 90` の形）。読めなければ初期値を使う。
    var focusChoicesText: String {
        didSet { defaults.set(focusChoicesText, forKey: Key.focusChoices) }
    }

    var focusChoices: [Int] {
        WorkMode.focusChoices(text: focusChoicesText) ?? WorkMode.standardFocusChoices
    }

    /// 集中モードにしたときの既定の長さ（分）。
    var defaultFocusMinutes: Int {
        didSet { defaults.set(defaultFocusMinutes, forKey: Key.defaultFocusMinutes) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        vaultURL = defaults.string(forKey: Key.vaultPath).map { URL(filePath: $0, directoryHint: .isDirectory) }
        shortcut = defaults.data(forKey: Key.shortcut)
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .default
        showMiniWindow = defaults.object(forKey: Key.showMiniWindow) as? Bool ?? true
        miniWindowCorner = defaults.string(forKey: Key.miniWindowCorner).flatMap(MiniWindowCorner.init) ?? .bottomRight
        focusOnShortcut = defaults.string(forKey: Key.focusOnShortcut) ?? ""
        focusOffShortcut = defaults.string(forKey: Key.focusOffShortcut) ?? ""
        checkSlotsText = defaults.string(forKey: Key.checkSlots) ?? CheckSlotSchedule.standard.text
        func minutes(_ key: String, _ fallback: Int) -> Int {
            defaults.object(forKey: key) == nil ? fallback : defaults.integer(forKey: key)
        }
        dayStartMinutes = minutes(Key.dayStart, 9 * 60)
        dayEndMinutes = minutes(Key.dayEnd, 18 * 60)
        lunchStartMinutes = minutes(Key.lunchStart, 12 * 60)
        lunchEndMinutes = minutes(Key.lunchEnd, 13 * 60)
        focusChoicesText = defaults.string(forKey: Key.focusChoices)
            ?? WorkMode.standardFocusChoices.map(String.init).joined(separator: ", ")
        defaultFocusMinutes = minutes(Key.defaultFocusMinutes, WorkMode.defaultFocusMinutes)
        miniWindowOrigin = (defaults.array(forKey: Key.miniWindowOrigin) as? [Double]).flatMap { values in
            values.count == 2 ? CGPoint(x: values[0], y: values[1]) : nil
        }
    }
}
