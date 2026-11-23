import SwiftUI
import WorkdeckCore

struct InboxPanelView: View {
    @Bindable var model: InboxPanelModel
    var chooseVault: () -> Void
    /// 中身の高さが変わったとき。パネルの大きさを合わせるのに使う。
    var onHeightChange: (CGFloat) -> Void

    @FocusState private var titleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.needsVault {
                vaultPrompt
            } else {
                form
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
                model.form.setFocus(.title)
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
            isFocused: model.form.focus == .kind
        ) { model.form.kind = $0 }

        if model.form.kind == .awaitingReply {
            ChoiceRow(
                options: CheckSlotChoice.allCases.map { ($0, $0.label) },
                selection: model.form.slot,
                isFocused: model.form.focus == .slot
            ) { model.form.slot = $0 }
        }

        footer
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
        .overlay(Capsule().strokeBorder(Color.accentColor, lineWidth: model.form.focus == .link ? 2 : 0))
    }

    private var footer: some View {
        HStack {
            switch model.status {
            case .none, .saving:
                Text("Enterで保存　Tabで移動　Escで閉じる")
                    .foregroundStyle(.secondary)
            case .error(let message):
                Text(message)
                    .foregroundStyle(.red)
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
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: isFocused ? 2 : 0))
    }
}
