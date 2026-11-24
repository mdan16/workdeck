import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI
import WorkdeckCore

@MainActor
@Observable
final class TaskPickerModel {
    var query = ""
    var tasks: [LocatedTask] = []
    var selection = 0
    var loading = false
    var message: String?
    /// 計測を始められなかった理由。
    var error: String?
    var queryFocusRequest = 0

    let clock: any WorkdeckClock

    init(clock: any WorkdeckClock) {
        self.clock = clock
    }

    var candidates: [LocatedTask] {
        TaskPicker.candidates(from: tasks, today: TaskDate(date: clock.now(), calendar: .current), query: query)
    }
}

/// 計測するタスクを選ぶパネル。文字で絞り込み、↑↓で選んでEnterで計測を始める。
@MainActor
final class TaskPickerController {
    private let settings: AppSettings
    private let timer: TimerController
    let model: TaskPickerModel

    private var panel: InputPanel?
    private var keyMonitor: Any?

    init(settings: AppSettings, timer: TimerController, clock: any WorkdeckClock) {
        self.settings = settings
        self.timer = timer
        model = TaskPickerModel(clock: clock)
    }

    func show() {
        model.query = ""
        model.selection = 0
        model.message = nil
        model.error = nil
        let panel = self.panel ?? makePanel()
        position(panel)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        model.queryFocusRequest += 1
        load()
    }

    func close() {
        removeKeyMonitor()
        panel?.orderOut(nil)
    }

    private func load() {
        guard let root = settings.vaultURL else {
            model.tasks = []
            model.message = "Vaultのフォルダが未設定です"
            return
        }
        model.loading = true
        let clock = model.clock
        Task {
            let result = await Task.detached { Result { try Vault(root: root, clock: clock).allTasks() } }.value
            model.loading = false
            switch result {
            case .success(let tasks):
                model.tasks = tasks
            case .failure(let error):
                model.message = "読み込めませんでした（\(error)）"
            }
        }
    }

    private func choose() {
        let candidates = model.candidates
        guard candidates.indices.contains(model.selection) else { return }
        let task = candidates[model.selection]
        model.error = nil
        Task {
            if let error = await timer.begin(task) {
                model.error = error
            } else {
                close()
            }
        }
    }

    // MARK: - キーボード

    private func handle(_ event: NSEvent) -> Bool {
        guard let panel, event.window === panel, !panel.isComposingText else { return false }
        if event.modifierFlags.contains(.command) {
            return panel.performEditCommand(event)
        }
        let count = model.candidates.count
        switch Int(event.keyCode) {
        case kVK_Escape:
            close()
        case kVK_Return, kVK_ANSI_KeypadEnter:
            choose()
        case kVK_DownArrow:
            model.selection = min(model.selection + 1, max(count - 1, 0))
        case kVK_UpArrow:
            model.selection = max(model.selection - 1, 0)
        default:
            return false
        }
        return true
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                self?.handle(event) ?? false
            }
            return handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
    }

    // MARK: - パネル

    private func makePanel() -> InputPanel {
        let panel = InputPanel()
        // 大きさは固定にする（中身に合わせて変えると、レイアウトが再帰して落ちることがある）
        let hosting = NSHostingController(rootView: TaskPickerView(model: model) { [weak self] index in
            self?.model.selection = index
            self?.choose()
        })
        hosting.sizingOptions = []
        panel.contentViewController = hosting
        panel.setContentSize(NSSize(width: 520, height: TaskPickerView.height))
        panel.onResignKey = { [weak self] in
            MainActor.assumeIsolated { self?.close() }
        }
        self.panel = panel
        return panel
    }

    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        let frame = screen.visibleFrame
        panel.setFrameTopLeftPoint(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.maxY - frame.height * 0.22))
    }
}

struct TaskPickerView: View {
    static let height: CGFloat = 380

    @Bindable var model: TaskPickerModel
    var choose: (Int) -> Void

    @FocusState private var queryFocused: Bool

    var body: some View {
        let candidates = model.candidates
        VStack(alignment: .leading, spacing: 8) {
            TextField("計測するタスクを探す", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 20))
                .focused($queryFocused)
                .onChange(of: model.query) { model.selection = 0 }

            Divider()

            if let message = model.message {
                Text(message).foregroundStyle(.secondary)
                Spacer()
            } else if model.loading && model.tasks.isEmpty {
                Text("読み込み中…").foregroundStyle(.secondary)
                Spacer()
            } else if candidates.isEmpty {
                Text("タスクが見つかりません").foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(candidates.enumerated()), id: \.offset) { index, located in
                                row(located, selected: index == model.selection)
                                    .id(index)
                                    .contentShape(Rectangle())
                                    .onTapGesture { choose(index) }
                            }
                        }
                    }
                    .onChange(of: model.selection) { proxy.scrollTo(model.selection) }
                }
            }

            if let error = model.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else {
                Text("↑↓で選ぶ　Enterで計測を始める　Escで閉じる")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 520, height: Self.height, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.25)))
        .onChange(of: model.queryFocusRequest) { queryFocused = true }
    }

    private func row(_ located: LocatedTask, selected: Bool) -> some View {
        HStack {
            Text(located.task.title).lineLimit(1)
            Spacer()
            if let scheduled = located.task.scheduled {
                Text("⏳ \(scheduled)").foregroundStyle(.secondary)
            }
            Text(located.path.split(separator: "/").last.map { String($0.dropLast(3)) } ?? "")
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor.opacity(0.25) : .clear))
    }
}
