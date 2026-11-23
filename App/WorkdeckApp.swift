import AppKit
import SwiftUI

@main
struct WorkdeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("workdeck", systemImage: "tray.and.arrow.down") {
            MenuContent(controller: appDelegate.controller)
        }
        Settings {
            SettingsView(controller: appDelegate.controller)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = AppController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.start()
    }
}

private struct MenuContent: View {
    let controller: AppController
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("受け箱に追加（\(controller.settings.shortcut.displayString)）") {
            controller.inboxPanel.show()
        }
        Button("タスクを選んで計測…") {
            controller.taskPicker.show()
        }
        if let session = controller.timer.session {
            Button("タイマーを止める（\(session.title)）") {
                controller.timer.stop()
            }
        }
        Toggle("小窓を表示", isOn: Binding(
            get: { controller.settings.showMiniWindow },
            set: { controller.setMiniWindowVisible($0) }
        ))
        Divider()
        Button("設定…") {
            NSApp.activate()
            openSettings()
        }
        Button("終了") {
            NSApp.terminate(nil)
        }
    }
}
