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
    let meetingTitleFocused: FocusState<Bool>.Binding
    /// 集中する長さの選択肢にいるとき（枠を付ける）。
    var focusLengthFocused = false
    /// 「自由…」の入力欄をクリックしたとき。
    var onCustomFocusField: () -> Void = {}
    var pickTask: () -> Void

    @FocusState private var customFocusFieldFocused: Bool
    var chooseMeetingNote: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let message = board.message ?? board.mode.message {
                Text(message).font(.caption).foregroundStyle(.red)
            }
            if board.heldCheckCount > 0 {
                Text("返信確認 \(board.heldCheckCount)件（\(board.mode.mode.label)モードが終わったら出します）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                    taskRow(check.task, badge: check.isMyTurn ? "あとで返信" : "返信待ち")
                    checkActions(check)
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
            ForEach(board.todayShown, id: \.rawLine) { task in
                taskRow(task, badge: DisplayRules.todayBadge(task.task, today: board.today))
            }
            if today.count > board.todayShown.count {
                Text("ほか\(today.count - DisplayRules.todayLimit)件").foregroundStyle(.secondary)
            }
        }
        HStack(spacing: 16) {
            Text("返信 \(board.replying.count)件")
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
        focusLengthPicker
        if let remaining = board.mode.state.focusRemaining(now: board.clock.now()) {
            TimelineView(.periodic(from: board.mode.state.since, by: 1)) { _ in
                let left = Int(board.mode.state.focusRemaining(now: board.clock.now()) ?? remaining)
                Text(left > 0 ? String(format: "残り %d:%02d", left / 60, left % 60) : "\(board.mode.state.focusLength)分たちました")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// 集中する長さ（← → か ⌃P・⌃N で選ぶ。「自由…」で分を入れる）。
    private var focusLengthPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text("集中する長さ").font(.caption).foregroundStyle(.secondary)
                ForEach(board.focusOptions, id: \.self) { minutes in
                    chip("\(minutes)分", selected: !board.customFocusSelected && minutes == board.mode.state.focusLength) {
                        board.chooseFocus(minutes)
                    }
                }
                chip("自由…", selected: board.customFocusSelected) {
                    board.beginCustomFocus()
                }
            }
            .padding(3)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: focusLengthFocused ? 2 : 0))
            if board.customFocusSelected {
                HStack(spacing: 4) {
                    TextField("分", text: $board.customFocusDraft)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                        .focused($customFocusFieldFocused)
                    Text("分（Enterで決める）").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of: board.customFocusRequest) { customFocusFieldFocused = true }
        .onChange(of: customFocusFieldFocused) {
            if customFocusFieldFocused { onCustomFocusField() }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.1)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
    }

    // MARK: - 会議

    @ViewBuilder
    private var meeting: some View {
        section("会議") {
            TextField("会議の名前（任意・Enterで保存）", text: $board.meetingTitleDraft)
                .textFieldStyle(.roundedBorder)
                .focused(meetingTitleFocused)
            TimelineView(.periodic(from: board.mode.state.since, by: 1)) { context in
                Text("\(board.mode.state.since.formatted(date: .omitted, time: .shortened))から　\(duration(max(0, context.date.timeIntervalSince(board.mode.state.since))))")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        section("会議メモ") {
            if let note = board.mode.state.meetingNote {
                Text(Pickers.noteName(note)).lineLimit(1)
            }
            Button(board.mode.state.meetingNote == nil ? "会議メモを選ぶ" : "会議メモを選び直す", action: chooseMeetingNote)
                .focusable(false)
        }
        Text("ほかのモードにすると、作業時間に #会議 を付けて記録します").font(.caption).foregroundStyle(.secondary)
    }



    // MARK: - 締め

    @ViewBuilder
    private var closing: some View {
        section("受け箱 \(board.inbox.count)件") {
            limitedRows(board.inbox)
        }
        section("自分が返信 \(board.replying.count)件") {
            limitedRows(board.replying)
        }
        section("相手待ち \(board.waiting.count)件") {
            limitedRows(board.waiting)
        }
        section("今日の作業時間") {
            HStack(spacing: 16) {
                Text("作業 \(duration(board.workLogTotals.work))")
                Text("会議 \(duration(board.workLogTotals.meeting))")
            }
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

    private func duration(_ interval: TimeInterval) -> String {
        let minutes = Int(interval / 60)
        return "\(minutes / 60)時間\(minutes % 60)分"
    }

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

    /// 返信確認を1件ずつ処理するボタン（一覧で選んでいるときは数字キーでも押せる）。
    private func checkActions(_ check: DueCheck) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if check.suggestsReminder {
                Text("\(check.postponed)回続けて「\(check.isMyTurn ? "あとで" : "まだ")」です。開いて\(check.isMyTurn ? "返信" : "催促")しますか？")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            HStack(spacing: 6) {
                ForEach(Array(board.actions(for: check).enumerated()), id: \.offset) { index, action in
                    actionButton(action.title, key: index + 1, prominent: action.prominent, action: action.perform)
                        .disabled(!action.enabled)
                }
            }
        }
        .padding(.leading, 12)
    }

    private func actionButton(_ title: String, key: Int, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(title)
                Text("\(key)").font(.caption2).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(prominent ? Color.orange.opacity(0.3) : Color.secondary.opacity(0.12))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .font(.caption)
    }

    private func taskRow(_ task: LocatedTask, badge: String? = nil) -> some View {
        let done = board.isDone(task)
        return HStack(spacing: 6) {
            Text(task.task.title)
                .lineLimit(1)
                .strikethrough(done)
                .foregroundStyle(done ? .secondary : .primary)
            if let badge, !done {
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
