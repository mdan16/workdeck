import AppKit
import SwiftUI
import WorkdeckCore

/// 1日の計画のウィンドウ。朝（または前日の締め）に開く普通のウィンドウ。
@MainActor
final class PlanWindowController {
    private static let size = NSSize(width: 820, height: 640)

    let model: PlanModel
    private var window: NSWindow?

    init(model: PlanModel) {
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
        let hosting = NSHostingController(rootView: PlanView(model: model).frame(width: Self.size.width, height: Self.size.height))
        hosting.sizingOptions = []
        let window = NSWindow(contentViewController: hosting)
        window.title = "1日の計画"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(Self.size)
        window.isReleasedWhenClosed = false
        self.window = window
        return window
    }
}

struct PlanView: View {
    @Bindable var model: PlanModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            HStack(alignment: .top, spacing: 16) {
                timeline
                    .frame(width: 400)
                Divider()
                VStack(alignment: .leading, spacing: 14) {
                    todayList
                    thisWeekList
                    meetingForm
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .padding(16)
        .disabled(!model.hasDailyNote)
        .font(.callout)
    }

    // MARK: - 見出しと警告

    private var header: some View {
        let capacity = model.capacity
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(model.today.description) の計画").font(.headline)
            if let message = model.message {
                Text(message).foregroundStyle(.red)
            } else if !model.hasDailyNote {
                Text("今日のデイリーノート（\(model.dailyNotePath)）がありません。Obsidianで作ってから計画してください")
                    .foregroundStyle(.red)
            }
            HStack(spacing: 14) {
                Text("空き \(duration(capacity.availableMinutes))")
                Text("見積もり \(duration(capacity.estimatedMinutes))")
                    .foregroundStyle(capacity.isOverAvailable ? Color.red : .primary)
                if capacity.unestimatedCount > 0 {
                    Text("見積もりなし \(capacity.unestimatedCount)件").foregroundStyle(.secondary)
                }
            }
            if capacity.isOverAvailable {
                Text("見積もりの合計が空き時間を超えています。今日のタスクを減らすか、見積もりを見直してください")
                    .foregroundStyle(.red)
            }
            if capacity.isOverLimit {
                Text("今日のタスクが \(capacity.todayCount)件あります（上限 \(DisplayRules.todayLimit)件）")
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: - タイムライン

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("タイムライン").font(.subheadline.weight(.semibold))
                Spacer()
                Button("組み直す") { model.reschedule() }
                    .help("まだ終わっていない集中ブロックを、今から順番に空き時間へ入れ直します")
            }
            if let notice = model.notice {
                Text(notice).font(.caption).foregroundStyle(.orange)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(model.rows) { row in
                        switch row {
                        case .entry(let entry): entryRow(entry)
                        case .free(let range): freeRow(range)
                        }
                    }
                }
            }
        }
    }

    private func entryRow(_ entry: ScheduleEntry) -> some View {
        let color: Color = switch entry.kind {
        case .focus: .accentColor
        case .meeting: .purple
        case .checkSlot, .lunch: .secondary
        }
        return HStack(spacing: 8) {
            Text("\(entry.range.start.label) - \(entry.range.end.label)")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Text(label(entry)).lineLimit(1)
            Spacer(minLength: 0)
            if !entry.isFixed || isMeeting(entry) {
                Button {
                    model.remove(entry)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("外す")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(color.opacity(0.15)))
    }

    private func freeRow(_ range: TimeRange) -> some View {
        HStack(spacing: 8) {
            Text("\(range.start.label) - \(range.end.label)")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Text("空き \(duration(range.minutes))").foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if let key = model.selectedTaskKey {
                Button("ここに入れる") { model.place(taskKey: key, in: range) }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4]))
                .foregroundStyle(.secondary)
        )
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { keys, _ in
            guard let key = keys.first else { return false }
            model.place(taskKey: key, in: range)
            return true
        }
    }

    // MARK: - 今日のタスク

    private var todayList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("今日のタスク（空き時間へドラッグするか、選んで「ここに入れる」）").font(.subheadline.weight(.semibold))
            let tasks = model.todayTasks
            if tasks.isEmpty {
                Text("予定日が今日のタスクはありません").foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(tasks, id: \.rawLine) { task in
                        todayRow(task)
                    }
                }
            }
            .frame(maxHeight: 260)
        }
    }

    private func todayRow(_ task: LocatedTask) -> some View {
        let key = PlanModel.key(task)
        let selected = model.selectedTaskKey == key
        return HStack(spacing: 6) {
            Text(task.task.title).lineLimit(1)
            if let placed = model.placedTime(for: task) {
                Text(placed.label).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Picker("", selection: Binding(
                get: { model.estimate(for: task) ?? 0 },
                set: { if $0 > 0 { model.setEstimate($0, for: task) } }
            )) {
                Text("見積もり").tag(0)
                ForEach(DisplayRules.estimateChoices, id: \.self) { Text("\($0)分").tag($0) }
            }
            .labelsHidden()
            .frame(width: 96)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 5).fill(selected ? Color.accentColor.opacity(0.25) : .clear))
        .contentShape(Rectangle())
        .onTapGesture { model.selectedTaskKey = selected ? nil : key }
        .draggable(key)
    }

    // MARK: - 今週の候補

    @ViewBuilder
    private var thisWeekList: some View {
        let tasks = model.thisWeek
        if !tasks.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("今週の候補（#\(DisplayRules.thisWeekTag)）").font(.subheadline.weight(.semibold))
                ForEach(tasks, id: \.rawLine) { task in
                    HStack {
                        Text(task.task.title).lineLimit(1)
                        Spacer(minLength: 0)
                        Button("今日やる") { model.adopt(task) }
                    }
                }
            }
        }
    }

    // MARK: - 会議

    private var meetingForm: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("会議を入れる").font(.subheadline.weight(.semibold))
            HStack(spacing: 6) {
                TextField("会議の名前", text: $model.meetingTitle)
                    .textFieldStyle(.roundedBorder)
                timePicker($model.meetingStart)
                Text("〜")
                timePicker($model.meetingEnd)
                Button("追加") { model.addMeeting() }
            }
        }
    }

    private func timePicker(_ selection: Binding<Int>) -> some View {
        Picker("", selection: selection) {
            ForEach(model.quarterHours, id: \.self) { Text(ClockTime(minutes: $0).label).tag($0) }
        }
        .labelsHidden()
        .frame(width: 80)
    }

    // MARK: - 部品

    private func label(_ entry: ScheduleEntry) -> String {
        switch entry.kind {
        case .focus(_, _, let title): "集中 \(title)"
        case .meeting(let name): "会議 \(name)"
        case .checkSlot: "確認枠"
        case .lunch: "昼休み"
        }
    }

    private func isMeeting(_ entry: ScheduleEntry) -> Bool {
        if case .meeting = entry.kind { return true }
        return false
    }

    private func duration(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60)時間\(minutes % 60 == 0 ? "" : "\(minutes % 60)分")" : "\(minutes)分"
    }
}
