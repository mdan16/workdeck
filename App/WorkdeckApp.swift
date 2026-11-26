import AppKit
import SwiftUI
import WorkdeckCore

@main
struct WorkdeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("workdeck", systemImage: "tray.and.arrow.down") {
            MenuContent(controller: appDelegate.controller)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = AppController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.start()
    }

    /// 起動中にもう一度開かれたら（Spotlight や Finder から）、設定画面を出す。
    /// メニューバーのアイコンが隠れていても設定にたどり着けるようにするため。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        controller.settingsWindow.show()
        return false
    }
}

private struct MenuContent: View {
    let controller: AppController

    var body: some View {
        Button("受け箱に追加（\(controller.settings.shortcut.displayString)）") {
            controller.inboxPanel.show()
        }
        Button("タスクを選んで計測…") {
            controller.taskPicker.show()
        }
        .disabled(controller.mode.mode == .meeting)
        if let session = controller.timer.session {
            Button("タイマーを止める（\(session.title)）") {
                controller.timer.stop()
            }
        }
        Menu("モード：\(controller.mode.mode.label)") {
            ForEach(WorkMode.allCases, id: \.self) { item in
                Button(item == controller.mode.mode ? "✓ \(item.label)" : item.label) {
                    controller.mode.select(item)
                }
            }
        }
        Toggle("小窓を表示", isOn: Binding(
            get: { controller.settings.showMiniWindow },
            set: { controller.setMiniWindowVisible($0) }
        ))
        Button("1日の計画…") {
            controller.planWindow.show()
        }
        Button("終業前の締め…") {
            controller.closingWindow.show()
        }
        Divider()
        Button("設定…") {
            controller.settingsWindow.show()
        }
        Button("終了") {
            NSApp.terminate(nil)
        }
    }
}
