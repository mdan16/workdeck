import AppKit
import Observation
import WorkdeckCore

/// アプリ全体の部品をつなぐ。
@MainActor
@Observable
final class AppController {
    let clock: any WorkdeckClock = SystemClock()
    let settings = AppSettings()
    @ObservationIgnored private(set) lazy var clipboard = ClipboardWatcher(clock: clock)
    @ObservationIgnored private(set) lazy var inboxPanel = InboxPanelController(
        settings: settings, clipboard: clipboard, clock: clock
    ) { [weak self] in
        self?.chooseVault()
    }

    /// 起動時にショートカットを登録できたか。
    private(set) var shortcutRegistered = true

    func start() {
        clipboard.start()
        HotKeyCenter.shared.onPress = { [weak self] in
            self?.inboxPanel.toggle()
        }
        shortcutRegistered = HotKeyCenter.shared.register(settings.shortcut)
    }

    /// 登録できなければ元のショートカットに戻して false を返す。
    func changeShortcut(_ shortcut: Shortcut) -> Bool {
        if HotKeyCenter.shared.register(shortcut) {
            settings.shortcut = shortcut
            shortcutRegistered = true
            return true
        }
        shortcutRegistered = HotKeyCenter.shared.register(settings.shortcut)
        return false
    }

    /// 設定画面でキーを記録している間は、今のショートカットを外す。
    func suspendShortcut() {
        HotKeyCenter.shared.unregister()
    }

    func resumeShortcut() {
        shortcutRegistered = HotKeyCenter.shared.register(settings.shortcut)
    }

    func chooseVault() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "選ぶ"
        panel.message = "ObsidianのVaultのフォルダを選んでください"
        panel.directoryURL = settings.vaultURL
        if panel.runModal() == .OK, let url = panel.url {
            settings.vaultURL = url
        }
    }
}
