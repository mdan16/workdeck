import AppKit
import SwiftUI
import WorkdeckCore

/// 終業前の締めのウィンドウ。終業前に開く普通のウィンドウ。
@MainActor
final class ClosingWindowController {
    private static let size = NSSize(width: 640, height: 680)

    let model: ClosingModel
    private var window: NSWindow?

    init(model: ClosingModel) {
        self.model = model
    }

    func show() {
        let window = self.window ?? makeWindow()
        model.reload()
        NSApp.activate()
        if !window.isVisible {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        // 大きさは固定にする（中身に合わせて変えると、レイアウトが再帰して落ちることがある）
        let hosting = NSHostingController(rootView: ClosingView(model: model).frame(width: Self.size.width, height: Self.size.height))
        hosting.sizingOptions = []
        let window = NSWindow(contentViewController: hosting)
        window.title = "終業前の締め"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(Self.size)
        window.isReleasedWhenClosed = false
        self.window = window
        return window
    }
}

struct ClosingView: View {
    let model: ClosingModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let message = model.message {
                    Text(message).foregroundStyle(.red)
                }
                inboxStep
                todayStep
                workTimeStep
                tomorrowStep
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.callout)
    }

    // MARK: - 1. 受け箱の仕分け

    private var inboxStep: some View {
        let tasks = model.inbox
        return step(1, "受け箱の仕分け", done: tasks.isEmpty) {
            if tasks.isEmpty {
                Text("受け箱は空です").foregroundStyle(.secondary)
            }
            ForEach(tasks, id: \.rawLine) { task in
                row(task) {
                    Button("ノートへ移す…") { model.beginMove(task) }
                    Button("今日") { model.sort(task, .today) }
                    Button("明日") { model.sort(task, .tomorrow) }
                    Button("完了") { model.sort(task, .done) }
                    Button("削除") { model.sort(task, .delete) }
                }
            }
        }
    }

    // MARK: - 2. 残った「今日」

    private var todayStep: some View {
        let tasks = model.remainingToday
        return step(2, "残った「今日」の行き先", done: tasks.isEmpty) {
            if tasks.isEmpty {
                Text("今日のタスクはすべて片付いています").foregroundStyle(.secondary)
            } else {
                Text("黙って持ち越さず、1件ずつ行き先を決めます").foregroundStyle(.secondary)
            }
            ForEach(tasks, id: \.rawLine) { task in
                row(task) {
                    Button("明日へ") { model.decide(task, .tomorrow) }
                    Button("今週のどこかへ") { model.decide(task, .thisWeek) }
                    Button("バックログへ戻す") { model.decide(task, .backlog) }
                }
            }
        }
    }

    // MARK: - 3. 作業時間

    private var workTimeStep: some View {
        step(3, "作業時間の確認", done: nil) {
            HStack(spacing: 16) {
                Text("作業 \(duration(model.totals.work))")
                Text("会議 \(duration(model.totals.meeting))")
                Button("デイリーノートを開く") { model.openDailyNote() }
            }
        }
    }

    // MARK: - 4. 明日の計画

    private var tomorrowStep: some View {
        step(4, "明日の計画", done: nil) {
            let tomorrow = model.tomorrow
            Text("明日のタスク（\(tomorrow.count)件）").font(.callout.weight(.semibold))
            if tomorrow.isEmpty {
                Text("予定日が明日のタスクはありません").foregroundStyle(.secondary)
            }
            ForEach(tomorrow, id: \.rawLine) { task in
                row(task) { EmptyView() }
            }
            let week = model.thisWeek
            if !week.isEmpty {
                Text("今週の候補（#\(DisplayRules.thisWeekTag)）").font(.callout.weight(.semibold)).padding(.top, 4)
                ForEach(week, id: \.rawLine) { task in
                    row(task) {
                        Button("明日やる") { model.adoptForTomorrow(task) }
                    }
                }
            }
            Text("時刻の割り振りは、明日の朝に「1日の計画」で行います").foregroundStyle(.secondary)
        }
    }

    // MARK: - 部品

    private func step<Content: View>(_ number: Int, _ title: String, done: Bool?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("\(number). \(title)").font(.headline)
                if done == true {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
            }
            content()
        }
    }

    private func row<Actions: View>(_ task: LocatedTask, @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(task.task.title).lineLimit(1)
                Text(Pickers.noteName(task.path)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            actions()
        }
        .controlSize(.small)
        .padding(.vertical, 2)
    }

    private func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        return "\(minutes / 60)時間\(minutes % 60)分"
    }
}
