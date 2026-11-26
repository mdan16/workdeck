import SwiftUI
import WorkdeckCore

struct InboxPanelView: View {
    @Bindable var model: InboxPanelModel
    var chooseVault: () -> Void
    /// 中身の高さが変わったとき。パネルの大きさを合わせるのに使う。
    var onHeightChange: (CGFloat) -> Void
    var pickTask: () -> Void
    var chooseMeetingNote: () -> Void

    @FocusState private var titleFocused: Bool
    @FocusState private var nextStepFocused: Bool
    @FocusState private var meetingTitleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.needsVault {
                vaultPrompt
            } else {
                form
                Divider()
                ModeBar(mode: model.board.mode)
                BoardView(
                    board: model.board,
                    focused: model.focus == .board,
                    nextStepFocused: $nextStepFocused,
                    meetingTitleFocused: $meetingTitleFocused,
                    focusLengthFocused: model.focus == .focusLength,
                    onCustomFocusField: { model.boardFocus = .focusMinutes },
                    pickTask: pickTask,
                    chooseMeetingNote: chooseMeetingNote
                )
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 14)
        .frame(width: 520, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.25)))
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeightChange($0) }
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: model.titleFocusRequest) {
            titleFocused = true
        }
        .onChange(of: titleFocused) {
            if titleFocused {
                model.boardFocus = nil
                model.form.setFocus(.title)
            }
        }
        .onChange(of: model.nextStepFocusRequest) {
            nextStepFocused = true
        }
        .onChange(of: nextStepFocused) {
            if nextStepFocused {
                model.boardFocus = .nextStep
            }
        }
        .onChange(of: model.meetingTitleFocusRequest) {
            meetingTitleFocused = true
        }
        .onChange(of: meetingTitleFocused) {
            if meetingTitleFocused {
                model.boardFocus = .meetingTitle
            }
        }
    }

    private var vaultPrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Vaultのフォルダが未設定です")
                .font(.headline)
            Text("受け箱（Inbox.md）を置く、ObsidianのVaultを選んでください。")
                .foregroundStyle(.secondary)
            Button("Vaultを選ぶ…", action: chooseVault)
        }
    }

    @ViewBuilder
    private var form: some View {
        TextField("受け箱に入れる", text: $model.form.title)
            .textFieldStyle(.plain)
            .font(.system(size: 20))
            .focused($titleFocused)
            .onChange(of: model.form.title) {
                if case .error = model.status {
                    model.status = .none
                }
            }

        if let link = model.form.link {
            linkChip(link)
        }

        ChoiceRow(
            options: InboxKind.allCases.map { ($0, $0.label) },
            selection: model.form.kind,
            isFocused: model.focus == .form(.kind)
        ) { model.form.kind = $0 }

        if model.form.kind.hasCheck {
            ChoiceRow(
                options: model.form.slotOptions.map { ($0, $0.label) },
                selection: model.form.slot,
                isFocused: model.focus == .form(.slot)
            ) { model.form.slot = $0 }
        }

        footer
    }

    private var hint: String {
        switch model.focus {
        case .board:
            model.board.mode.mode == .normal
                ? "今日をすべて表示中　↑↓で選ぶ　⌥↑↓で順番　Enterで計測　⌘Enterで完了"
                : "↑↓で選ぶ　Enterで計測　⌘Enterで完了　Escで閉じる"
        case .focusLength:
            "←→（⌃P・⌃N）で集中する長さを選ぶ　「自由…」はEnterで分を入れる　Tabで移動"
        case .focusMinutes:
            "分を入れてEnterで決める　Tabで移動　Escで閉じる"
        case .nextStep:
            "Enterで次の1手を保存　Tabで移動　Escで閉じる"
        case .meetingTitle:
            "Enterで会議の名前を保存　Tabで移動　Escで閉じる"
        case .form:
            "Enterで保存　Tabで移動　⌘1〜4でモード　Escで閉じる"
        }
    }

    private func linkChip(_ link: WorkdeckCore.Link) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "link")
            Text(link.label).fontWeight(.medium)
            if let copiedAt = model.form.linkCopiedAt {
                // 開始時刻を描画のたびに変えると、描き直しが止まらなくなるため、コピーした時刻に固定する
                TimelineView(.periodic(from: copiedAt, by: 1)) { _ in
                    Text(copiedAgoLabel(copiedAt: copiedAt, now: model.clock.now()))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Button {
                model.form.removeLink()
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain)
            .focusable(false)
            .help("リンクを外す")
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.secondary.opacity(0.15)))
        .overlay(Capsule().strokeBorder(Color.accentColor, lineWidth: model.focus == .form(.link) ? 2 : 0))
    }

    private var footer: some View {
        HStack {
            switch model.status {
            case .none, .saving:
                Text(hint)
                    .foregroundStyle(.secondary)
            case .error(let message):
                Text(message)
                    .foregroundStyle(.red)
            case .note(let message):
                Text(message)
                    .foregroundStyle(.secondary)
            case .saved:
                Label("受け箱に追加しました", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            Spacer()
        }
        .font(.caption)
    }
}

/// 選択肢を横に並べたもの。フォーカスがあるときは ← → で選ぶ（キー操作はパネル側で受ける）。
private struct ChoiceRow<Value: Hashable>: View {
    let options: [(Value, String)]
    let selection: Value
    let isFocused: Bool
    let select: (Value) -> Void

    var body: some View {
        // 選択肢が多いとき（確認枠を細かく設定したとき）は横に動かし、選んでいるものが見えるようにする
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(options, id: \.0) { value, label in
                        Button {
                            select(value)
                        } label: {
                            Text(label)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(value == selection ? Color.accentColor.opacity(0.25) : Color.clear)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .focusable(false)
                        .id(value)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: selection) { proxy.scrollTo(selection) }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: isFocused ? 2 : 0))
    }
}
