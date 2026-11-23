import Foundation
import Observation

/// アプリの設定。Vault の場所やショートカットは UserDefaults に保存し、リポジトリには置かない。
@MainActor
@Observable
final class AppSettings {
    private enum Key {
        static let vaultPath = "vaultPath"
        static let shortcut = "inboxShortcut"
        static let showMiniWindow = "showMiniWindow"
        static let miniWindowCorner = "miniWindowCorner"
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

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        vaultURL = defaults.string(forKey: Key.vaultPath).map { URL(filePath: $0, directoryHint: .isDirectory) }
        shortcut = defaults.data(forKey: Key.shortcut)
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .default
        showMiniWindow = defaults.object(forKey: Key.showMiniWindow) as? Bool ?? true
        miniWindowCorner = defaults.string(forKey: Key.miniWindowCorner).flatMap(MiniWindowCorner.init) ?? .bottomRight
    }
}
