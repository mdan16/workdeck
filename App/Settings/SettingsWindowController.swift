import AppKit
import SwiftUI

/// 設定画面のウィンドウ。
///
/// SwiftUI の Settings シーンは macOS 14 以降 AppKit 側から開けないため、自前のウィンドウにする。
/// メニューバーのアイコンが隠れていても、アプリをもう一度開けば設定画面が出るようにするため。
@MainActor
final class SettingsWindowController {
    private static let size = NSSize(width: 480, height: 460)

    private let controller: AppController
    private var window: NSWindow?

    init(controller: AppController) {
        self.controller = controller
    }

    func show() {
        let window = self.window ?? makeWindow()
        NSApp.activate()
        if !window.isVisible {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: SettingsView(controller: controller)
            .frame(width: Self.size.width, height: Self.size.height))
        hosting.sizingOptions = []
        let window = NSWindow(contentViewController: hosting)
        window.title = "workdeck の設定"
        window.styleMask = [.titled, .closable]
        window.setContentSize(Self.size)
        window.isReleasedWhenClosed = false
        self.window = window
        return window
    }
}
