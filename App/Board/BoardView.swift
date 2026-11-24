import SwiftUI
import WorkdeckCore

/// モードの切り替えボタン（⌘1〜⌘4）。
struct ModeBar: View {
    let mode: ModeController

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(WorkMode.allCases.enumerated()), id: \.offset) { index, item in
                Button {
                    mode.select(item)
                } label: {
                    HStack(spacing: 4) {
                        Text(item.label)
                        Text("⌘\(index + 1)").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(item == mode.mode ? Color.accentColor.opacity(0.25) : .clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
            }
            Spacer()
        }
        .font(.callout)
    }
}

/// モードごとのタスク。
struct BoardView: View {
    @Bindable var board: BoardModel
    /// ↑↓で選んでいるときの見た目にするか。
    let focused: Bool
    let nextStepFocused: FocusState<Bool>.Binding
    var pickTask: () -> Void
    var chooseMeetingNote: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let message = board.message ?? board.mode.message {
                Text(message).font(.caption).foregroundStyle(.red)
            }
            switch board.mode.mode {
            case .normal: normal
            case .focus: focus
            case .meeting: meeting
            case .closing: closing
            }
        }
        .font(.callout)
    }

    // MARK: - 通常

    @ViewBuilder
    private var normal: some View {
        let due = board.dueChecks
        if !due.isEmpty {
            section("対応待ち") {
                ForEach(due, id: \.task.rawLine) { check in
                    taskRow(check.task, badge: "返信確認")
                }
            }
        }
        if let session = board.timer.session {
            section("今の1件") {
                Text(session.title).lineLimit(1)
                if let step = board.currentNextStep {
                    Text("次の1手：\(step)").foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        let today = board.todayAll
        section("今日") {
            if today.isEmpty {
                Text("予定日が今日のタスクはありません").foregroundStyle(.secondary)
            }
            ForEach(board.todayVisible, id: \.rawLine) { task in
                taskRow(task, badge: DisplayRules.carryOverDays(task.task, today: board.today).map { "\($0)日持ち越し" })
            }
            if today.count > DisplayRules.todayLimit {
                Text("ほか\(today.count - DisplayRules.todayLimit)件").foregroundStyle(.secondary)
            }
        }
        HStack(spacing: 16) {
            Text("待ち \(board.waiting.count)件")
            Text("受け箱 \(board.inbox.count)件")
        }
        .foregroundStyle(.secondary)
    }

    // MARK: - 集中

    @ViewBuilder
    private var focus: some View {
        section("今の1件") {
            if let session = board.timer.session {
                Text(session.title).font(.body.weight(.medium)).lineLimit(2)
                TextField("次の1手（Enterで保存）", text: $board.nextStepDraft)
                    .textFieldStyle(.roundedBorder)
                    .focused(nextStepFocused)
            } else {
                Button("計測するタスクを選ぶ", action: pickTask).focusable(false)
            }
        }
        if let remaining = board.mode.state.focusRemaining(now: board.clock.now()) {
            TimelineView(.periodic(from: board.mode.state.since, by: 1)) { _ in
                let left = Int(board.mode.state.focusRemaining(now: board.clock.now()) ?? remaining)
                Text(left > 0 ? String(format: "残り %d:%02d", left / 60, left % 60) : "50分たちました")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 会議

    @ViewBuilder
    private var meeting: some View {
        section("会議メモ") {
            if let note = board.mode.state.meetingNote {
                Text(Pickers.noteName(note)).lineLimit(1)
                Text("参加者：\(board.mode.participants.joined(separator: "、"))").foregroundStyle(.secondary).lineLimit(1)
            }
            Button("会議メモを選び直す", action: chooseMeetingNote).focusable(false)
        }
        section("参加者に関係するタスク") {
            let tasks = board.meetingTasks
            if tasks.isEmpty {
                Text("参加者の名前のタグ（#名前）が付いたタスクはありません").foregroundStyle(.secondary)
            }
            limitedRows(tasks)
        }
    }

    // MARK: - 締め

    @ViewBuilder
    private var closing: some View {
        section("受け箱 \(board.inbox.count)件") {
            limitedRows(board.inbox)
        }
        section("待ち \(board.waiting.count)件") {
            limitedRows(board.waiting)
        }
        section("今日の作業時間") {
            let minutes = Int(board.workLogTotal / 60)
            Text("\(minutes / 60)時間\(minutes % 60)分")
        }
        section("明日の候補") {
            let tomorrow = board.tomorrow
            if tomorrow.isEmpty {
                Text("予定日が明日のタスクはありません").foregroundStyle(.secondary)
            }
            limitedRows(tomorrow)
        }
    }

    // MARK: - 部品

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    @ViewBuilder
    private func limitedRows(_ tasks: [LocatedTask]) -> some View {
        ForEach(tasks.prefix(BoardModel.listLimit), id: \.rawLine) { taskRow($0) }
        if tasks.count > BoardModel.listLimit {
            Text("ほか\(tasks.count - BoardModel.listLimit)件").foregroundStyle(.secondary)
        }
    }

    private func taskRow(_ task: LocatedTask, badge: String? = nil) -> some View {
        HStack(spacing: 6) {
            Text(task.task.title).lineLimit(1)
            if let badge {
                Text(badge)
                    .font(.caption2)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.orange.opacity(0.2)))
            }
            Spacer(minLength: 0)
            Text(Pickers.noteName(task.path)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(board.isSelected(task, focused: focused) ? Color.accentColor.opacity(0.25) : .clear)
        )
    }
}
