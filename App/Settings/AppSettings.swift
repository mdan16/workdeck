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
        static let workStartHour = "workStartHour"
        static let workEndHour = "workEndHour"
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

    /// 返信確認で時刻を選べる作業時間（始業・終業の時）。
    var workStartHour: Int {
        didSet { defaults.set(workStartHour, forKey: Key.workStartHour) }
    }

    var workEndHour: Int {
        didSet { defaults.set(workEndHour, forKey: Key.workEndHour) }
    }

    var workHours: WorkHours {
        WorkHours(start: workStartHour, end: workEndHour)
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
        workStartHour = defaults.object(forKey: Key.workStartHour) == nil
            ? WorkHours.standard.start : defaults.integer(forKey: Key.workStartHour)
        workEndHour = defaults.object(forKey: Key.workEndHour) == nil
            ? WorkHours.standard.end : defaults.integer(forKey: Key.workEndHour)
    }
}
