import AppKit
import Carbon.HIToolbox
import SwiftUI
import WorkdeckCore

struct SettingsView: View {
    let controller: AppController

    var body: some View {
        Form {
            LabeledContent("Vault") {
                HStack {
                    Text(controller.settings.vaultURL?.path(percentEncoded: false) ?? "未設定")
                        .foregroundStyle(controller.settings.vaultURL == nil ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.head)
                    Button("選ぶ…") { controller.chooseVault() }
                }
            }
            LabeledContent("受け箱のショートカット") {
                ShortcutRecorder(controller: controller)
            }
            Toggle("小窓を表示", isOn: Binding(
                get: { controller.settings.showMiniWindow },
                set: { controller.setMiniWindowVisible($0) }
            ))
            Section {
                TextField("集中モードにしたとき", text: Binding(
                    get: { controller.settings.focusOnShortcut },
                    set: { controller.settings.focusOnShortcut = $0 }
                ), prompt: Text("例：集中モードをオン"))
                TextField("集中モードを終えたとき", text: Binding(
                    get: { controller.settings.focusOffShortcut },
                    set: { controller.settings.focusOffShortcut = $0 }
                ), prompt: Text("例：集中モードをオフ"))
            } header: {
                Text("実行するショートカット")
            } footer: {
                Text("ショートカットアプリで作ったショートカットの名前。macOS の集中モードの切り替えに使います。空なら何もしません。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LabeledContent("1日の時間帯") {
                timeRangePicker(
                    start: Binding(get: { controller.settings.dayStartMinutes }, set: { controller.settings.dayStartMinutes = $0 }),
                    end: Binding(get: { controller.settings.dayEndMinutes }, set: { controller.settings.dayEndMinutes = $0 }))
            }
            LabeledContent("昼休み") {
                timeRangePicker(
                    start: Binding(get: { controller.settings.lunchStartMinutes }, set: { controller.settings.lunchStartMinutes = $0 }),
                    end: Binding(get: { controller.settings.lunchEndMinutes }, set: { controller.settings.lunchEndMinutes = $0 }))
            }
            LabeledContent("集中する長さ") {
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 6) {
                        TextField("", text: Binding(
                            get: { controller.settings.focusChoicesText },
                            set: { controller.settings.focusChoicesText = $0 }
                        ), prompt: Text("15, 25, 50, 90"))
                        .frame(width: 150)
                        Text("分　既定")
                        Picker("", selection: Binding(
                            get: { controller.settings.defaultFocusMinutes },
                            set: { controller.settings.defaultFocusMinutes = $0 }
                        )) {
                            ForEach(Array(Set(controller.settings.focusChoices + [controller.settings.defaultFocusMinutes])).sorted(), id: \.self) {
                                Text("\($0)分").tag($0)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 80)
                    }
                    if WorkMode.focusChoices(text: controller.settings.focusChoicesText) == nil {
                        Text("「15, 25, 50」の形で入れてください（読めない間は初期値を使います）")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            LabeledContent("確認枠の時刻") {
                VStack(alignment: .trailing, spacing: 2) {
                    TextField("", text: Binding(
                        get: { controller.settings.checkSlotsText },
                        set: { controller.settings.checkSlotsText = $0 }
                    ), prompt: Text(CheckSlotSchedule.standard.text))
                    .frame(width: 220)
                    if CheckSlotSchedule(text: controller.settings.checkSlotsText) == nil {
                        Text("「10:00, 13:00」の形で入れてください（読めない間は初期値を使います）")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            Picker("小窓の位置", selection: Binding(
                get: { controller.settings.miniWindowCorner },
                set: { controller.setMiniWindowCorner($0) }
            )) {
                ForEach(MiniWindowCorner.allCases, id: \.self) { corner in
                    Text(corner.label).tag(corner)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
    }

    /// 30分ごとの時刻で、始まりと終わりを選ぶ。
    private func timeRangePicker(start: Binding<Int>, end: Binding<Int>) -> some View {
        HStack(spacing: 6) {
            halfHourPicker(start)
            Text("〜")
            halfHourPicker(end)
        }
    }

    private func halfHourPicker(_ selection: Binding<Int>) -> some View {
        Picker("", selection: selection) {
            ForEach(Array(stride(from: 0, through: 24 * 60, by: 30)), id: \.self) { minutes in
                Text(ClockTime(minutes: minutes).label).tag(minutes)
            }
        }
        .labelsHidden()
        .frame(width: 90)
    }
}

/// クリックしてから押したキーを、新しいショートカットにする。Escで取り消す。
private struct ShortcutRecorder: View {
    let controller: AppController

    @State private var recording = false
    @State private var monitor: Any?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Button(recording ? "キーを押す…" : controller.settings.shortcut.displayString) {
                recording ? stop() : start()
            }
            .monospaced()
            if let message {
                Text(message).font(.caption).foregroundStyle(.red)
            } else if !controller.shortcutRegistered {
                Text("ショートカットを登録できませんでした").font(.caption).foregroundStyle(.red)
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        message = nil
        controller.suspendShortcut()
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                record(event)
            }
            return nil
        }
    }

    private func record(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(Shortcut.relevantModifiers)
        if Int(event.keyCode) == kVK_Escape, flags.isEmpty {
            stop()
            return
        }
        guard let shortcut = Shortcut(event: event) else {
            message = "⌘・⌥・⌃のどれかと組み合わせてください"
            return
        }
        stop()
        if !controller.changeShortcut(shortcut) {
            message = "このショートカットは使えません"
        }
    }

    private func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        if recording {
            recording = false
            controller.resumeShortcut()
        }
    }
}
