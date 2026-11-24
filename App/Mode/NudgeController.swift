import AppKit
import SwiftUI
import WorkdeckCore

/// モードに合わないアプリを開いたときの声かけ。アプリは止めず、画面の上に小さく出すだけにする。
@MainActor
final class NudgeController {
    /// 集中モードで声をかけるアプリ（チャット）。
    static let chatApps: Set<String> = [
        "com.microsoft.teams2", "com.microsoft.teams", "com.tinyspeck.slackmacgap",
    ]
    /// 会議モードで声をかけるアプリ（エディタ・ターミナル）。
    static let workApps: Set<String> = [
        "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92",
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty",
    ]
    /// 同じアプリへの声かけは、この時間をあける。
    static let interval: TimeInterval = 5 * 60
    static let visibleDuration: TimeInterval = 12

    struct Action {
        var title: String
        var perform: () -> Void
    }

    private let mode: ModeController
    private let clock: any WorkdeckClock
    private let openInbox: () -> Void
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?
    private var lastNudged: [String: Date] = [:]
    private var observer: NSObjectProtocol?

    init(mode: ModeController, clock: any WorkdeckClock, openInbox: @escaping () -> Void) {
        self.mode = mode
        self.clock = clock
        self.openInbox = openInbox
    }

    func start() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let bundleID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { self?.appActivated(bundleID) }
        }
    }

    private func appActivated(_ bundleID: String?) {
        guard let bundleID else { return }
        switch mode.mode {
        case .focus where Self.chatApps.contains(bundleID):
            nudge(bundleID, "集中中です。受け箱に入れますか？", actions: [
                Action(title: "受け箱に入れる") { [weak self] in
                    self?.hide()
                    self?.openInbox()
                },
            ])
        case .meeting where Self.workApps.contains(bundleID):
            nudge(bundleID, "会議中です", actions: [])
        default:
            break
        }
    }

    private func nudge(_ bundleID: String, _ text: String, actions: [Action]) {
        let now = clock.now()
        if let last = lastNudged[bundleID], now.timeIntervalSince(last) < Self.interval { return }
        lastNudged[bundleID] = now
        show(text, actions: actions)
    }

    /// 声かけを出す。閉じるボタンは必ず付ける。
    func show(_ text: String, actions: [Action]) {
        let panel = self.panel ?? makePanel()
        let view = NudgeView(text: text, actions: actions) { [weak self] in self?.hide() }
        let hosting = FirstMouseHostingView(rootView: view)
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: NudgeView.size)
        panel.contentView = hosting
        if let screen = NSScreen.screens.first {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: frame.midX - NudgeView.size.width / 2, y: frame.maxY - NudgeView.size.height - 12))
        }
        panel.orderFrontRegardless()
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(Self.visibleDuration))
            if !Task.isCancelled { hide() }
        }
    }

    func hide() {
        hideTask?.cancel()
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: NudgeView.size),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: true
        )
        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.panel = panel
        return panel
    }
}

private struct NudgeView: View {
    static let size = NSSize(width: 380, height: 56)

    let text: String
    let actions: [NudgeController.Action]
    let close: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(text).font(.callout.weight(.medium)).lineLimit(2)
            Spacer(minLength: 0)
            ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                Button(action.title, action: action.perform)
            }
            Button("閉じる", action: close)
        }
        .padding(.horizontal, 14)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.25)))
    }
}
