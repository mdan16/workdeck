import AppKit
import SwiftUI
import WorkdeckCore

/// 小窓を置く画面の隅。
enum MiniWindowCorner: String, CaseIterable, Codable {
    case topLeft, topRight, bottomLeft, bottomRight

    var label: String {
        switch self {
        case .topLeft: "左上"
        case .topRight: "右上"
        case .bottomLeft: "左下"
        case .bottomRight: "右下"
        }
    }
}

/// キーを受け取らず、前面のアプリの邪魔をしない小窓。
private final class MiniPanel: NSPanel {
    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: MiniWindowView.size),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: true
        )
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class MiniWindowController {
    private let settings: AppSettings
    private let timer: TimerController
    private let checks: ReplyCheckWatcher
    private let mode: ModeController
    private let openInbox: () -> Void
    private let pickTask: () -> Void
    private var panel: MiniPanel?
    private var screenObserver: NSObjectProtocol?

    init(
        settings: AppSettings, timer: TimerController, checks: ReplyCheckWatcher, mode: ModeController,
        openInbox: @escaping () -> Void, pickTask: @escaping () -> Void
    ) {
        self.settings = settings
        self.timer = timer
        self.checks = checks
        self.mode = mode
        self.openInbox = openInbox
        self.pickTask = pickTask
    }

    func start() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        update()
    }

    /// 設定（表示・位置）に合わせて出し直す。
    func update() {
        guard settings.showMiniWindow else {
            panel?.orderOut(nil)
            return
        }
        let panel = self.panel ?? makePanel()
        place(panel)
        panel.orderFrontRegardless()
    }

    private func makePanel() -> MiniPanel {
        let panel = MiniPanel()
        let view = MiniWindowView(timer: timer, checks: checks, mode: mode, openInbox: openInbox, pickTask: pickTask)
        let hosting = FirstMouseHostingView(rootView: view)
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: MiniWindowView.size)
        panel.contentView = hosting
        self.panel = panel
        return panel
    }

    /// メニューバーのある画面の隅に置く。
    private func place(_ panel: NSPanel) {
        guard let screen = NSScreen.screens.first else { return }
        let frame = screen.visibleFrame
        let size = MiniWindowView.size
        let margin: CGFloat = 12
        let x = switch settings.miniWindowCorner {
        case .topLeft, .bottomLeft: frame.minX + margin
        case .topRight, .bottomRight: frame.maxX - size.width - margin
        }
        let y = switch settings.miniWindowCorner {
        case .bottomLeft, .bottomRight: frame.minY + margin
        case .topLeft, .topRight: frame.maxY - size.height - margin
        }
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
    }
}

struct MiniWindowView: View {
    static let size = NSSize(width: 300, height: 58)

    let timer: TimerController
    let checks: ReplyCheckWatcher
    let mode: ModeController
    var openInbox: () -> Void
    var pickTask: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(timer.session?.title ?? meetingTitle ?? "タイマー停止中")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(timer.session == nil && meetingTitle == nil ? .secondary : .primary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    if let text = mode.message {
                        Text(text).foregroundStyle(.red).lineLimit(1).help(text)
                    } else if let message = timer.message {
                        Text(message.text)
                            .foregroundStyle(message.isError ? Color.red : .secondary)
                            .lineLimit(1)
                            .help(message.text)
                    } else {
                        if let session = timer.session {
                            elapsed(since: session.startedAt)
                        } else if mode.state.mode == .meeting {
                            elapsed(since: mode.state.since)
                        }
                        modeLabel
                        Text("待ち \(checks.surfacedCount)")
                            .foregroundStyle(checks.surfacedCount > 0 ? Color.orange : .secondary)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button {
                timer.session == nil ? pickTask() : timer.stop()
            } label: {
                Image(systemName: timer.session == nil ? "play.fill" : "stop.fill")
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(timer.session == nil && mode.state.mode == .meeting)
            .help(timer.session == nil
                ? (mode.state.mode == .meeting ? "会議モードの間は計測できません" : "タスクを選んで計測")
                : "タイマーを止める")
        }
        .padding(.horizontal, 12)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.25)))
        .contentShape(Rectangle())
        .onTapGesture(perform: openInbox)
    }

    /// 会議モードの間に出す会議の名前（名前がなければ会議メモの名前）。
    private var meetingTitle: String? {
        guard mode.state.mode == .meeting else { return nil }
        return mode.state.meetingTitle ?? mode.state.meetingNote.map(Pickers.noteName) ?? "会議中"
    }

    /// モード。集中モードでは残り時間も出す。
    @ViewBuilder
    private var modeLabel: some View {
        if mode.state.mode == .focus {
            TimelineView(.periodic(from: mode.state.since, by: 1)) { context in
                let left = Int(mode.state.focusRemaining(now: context.date) ?? 0)
                Text(String(format: "集中 残り%d:%02d", left / 60, left % 60))
                    .monospacedDigit()
                    .foregroundStyle(left > 0 ? Color.accentColor : .orange)
            }
        } else {
            Text(mode.state.mode.label)
        }
    }

    private func elapsed(since start: Date) -> some View {
        TimelineView(.periodic(from: start, by: 1)) { context in
            let seconds = max(0, Int(context.date.timeIntervalSince(start)))
            Text(String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
    }
}
