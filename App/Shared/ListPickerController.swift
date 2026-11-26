import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI

/// 一覧の1行の見た目。
/// 一覧を読めなかったときに、そのままパネルに出す文言。
struct PickerMessage: Error, CustomStringConvertible {
    var description: String

    init(_ description: String) {
        self.description = description
    }
}

struct PickerRow {
    var title: String
    /// 右側に薄く出す補足（予定日やノート名など）。
    var detail: String = ""
}

@MainActor
@Observable
final class ListPickerModel<Item> {
    var query = ""
    var items: [Item] = []
    var selection = 0
    var loading = false
    var message: String?
    /// 選んだあとに失敗した理由。
    var error: String?
    var queryFocusRequest = 0

    @ObservationIgnored let filter: ([Item], String) -> [Item]

    init(filter: @escaping ([Item], String) -> [Item]) {
        self.filter = filter
    }

    var candidates: [Item] {
        filter(items, query)
    }
}

/// 文字で絞り込み、↑↓で選んでEnterで決める一覧のパネル（計測するタスク、会議メモなど）。
@MainActor
final class ListPickerController<Item: Sendable> {
    struct Configuration {
        var placeholder: String
        var hint: String
        /// 候補がないときの文言（入力中の文字から決める）。
        var emptyText: (String) -> String
        /// 一覧を読む。失敗したら、その理由をパネルに出す。
        var load: @MainActor () async throws -> [Item]
        var row: (Item) -> PickerRow
        var filter: ([Item], String) -> [Item]
        /// 選んだときの処理。失敗したら理由を返し、パネルは開いたままにする。
        var choose: @MainActor (Item) async -> String?
    }

    private let configuration: Configuration
    let model: ListPickerModel<Item>

    private var panel: InputPanel?
    private var keyMonitor: Any?

    init(_ configuration: Configuration) {
        self.configuration = configuration
        model = ListPickerModel(filter: configuration.filter)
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
        model.loading = true
        Task {
            do {
                model.items = try await configuration.load()
            } catch {
                model.items = []
                model.message = "\(error)"
            }
            model.loading = false
        }
    }

    private func choose(_ index: Int) {
        let candidates = model.candidates
        guard candidates.indices.contains(index) else { return }
        model.selection = index
        model.error = nil
        Task {
            if let error = await configuration.choose(candidates[index]) {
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
        if let offset = event.listMove {
            model.selection = min(max(model.selection + offset, 0), max(count - 1, 0))
            return true
        }
        switch Int(event.keyCode) {
        case kVK_Escape:
            close()
        case kVK_Return, kVK_ANSI_KeypadEnter:
            choose(model.selection)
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
        let view = ListPickerView(model: model, configuration: configuration) { [weak self] index in
            self?.choose(index)
        }
        // 大きさは固定にする（中身に合わせて変えると、レイアウトが再帰して落ちることがある）
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = []
        panel.contentViewController = hosting
        panel.setContentSize(NSSize(width: 520, height: ListPickerView<Item>.height))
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

struct ListPickerView<Item: Sendable>: View {
    static var height: CGFloat { 380 }

    @Bindable var model: ListPickerModel<Item>
    let configuration: ListPickerController<Item>.Configuration
    var choose: (Int) -> Void

    @FocusState private var queryFocused: Bool

    var body: some View {
        let candidates = model.candidates
        VStack(alignment: .leading, spacing: 8) {
            TextField(configuration.placeholder, text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 20))
                .focused($queryFocused)
                .onChange(of: model.query) { model.selection = 0 }

            Divider()

            if let message = model.message {
                Text(message).foregroundStyle(.secondary)
                Spacer()
            } else if model.loading && model.items.isEmpty {
                Text("読み込み中…").foregroundStyle(.secondary)
                Spacer()
            } else if candidates.isEmpty {
                Text(configuration.emptyText(model.query)).foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(candidates.enumerated()), id: \.offset) { index, item in
                                row(configuration.row(item), selected: index == model.selection)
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
                Text(error).font(.caption).foregroundStyle(.red)
            } else {
                Text(configuration.hint).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 520, height: Self.height, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.25)))
        .onChange(of: model.queryFocusRequest) { queryFocused = true }
    }

    private func row(_ row: PickerRow, selected: Bool) -> some View {
        HStack {
            Text(row.title).lineLimit(1)
            Spacer()
            Text(row.detail).foregroundStyle(.secondary).lineLimit(1)
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor.opacity(0.25) : .clear))
    }
}
