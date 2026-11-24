import AppKit
import Observation
import WorkdeckCore

/// 今のモードと、切り替えたときの動き。
///
/// - 集中：設定したショートカット（ショートカットアプリ）で通知を止め、50分を数える。計測中でなければタスクを選ぶ
/// - 会議：会議メモを選んで Obsidian で開き、参加者を覚える
/// - 締め：タイマーを止める
@MainActor
@Observable
final class ModeController {
    private(set) var state: ModeState
    /// 会議モードの参加者。
    private(set) var participants: [String] = []
    /// 失敗したときに小窓に出す文言。
    private(set) var message: String?

    private let settings: AppSettings
    private let timer: TimerController
    private let clock: any WorkdeckClock
    /// 集中の50分が終わったとき。
    @ObservationIgnored var onFocusEnded: (() -> Void)?
    /// 集中モードにしたが計測中のタスクがないとき。
    @ObservationIgnored var onNeedsTask: (() -> Void)?
    /// 会議モードにするとき（会議メモを選ぶ）。
    @ObservationIgnored var onChooseMeetingNote: (() -> Void)?
    @ObservationIgnored private var focusEndTimer: Timer?

    init(settings: AppSettings, timer: TimerController, clock: any WorkdeckClock) {
        self.settings = settings
        self.timer = timer
        self.clock = clock
        state = ModeState(mode: .normal, since: clock.now())
    }

    var mode: WorkMode { state.mode }

    /// state.json から読み直す（起動時、Vault を切り替えたとき）。
    func load() {
        guard let root = settings.vaultURL else { return }
        Task {
            let result = await Task.detached { Result { try ModeController.read(root) } }.value
            if case .success(let (state, participants)) = result, let state {
                self.state = state
                self.participants = participants
                scheduleFocusEnd()
            }
        }
    }

    /// モードを切り替える。会議モードは会議メモを選んでから切り替わる。
    func select(_ mode: WorkMode) {
        guard mode != state.mode || mode == .meeting else { return }
        switch mode {
        case .meeting:
            onChooseMeetingNote?()
        case .focus:
            apply(ModeState(mode: .focus, since: clock.now()), participants: [])
            if timer.session == nil {
                onNeedsTask?()
            }
        case .closing:
            apply(ModeState(mode: .closing, since: clock.now()), participants: [])
            timer.stop()
        case .normal:
            apply(ModeState(mode: .normal, since: clock.now()), participants: [])
        }
    }

    /// 会議メモを選んで会議モードにする。メモは Obsidian で開く。
    func startMeeting(_ note: MeetingNote) async -> String? {
        apply(ModeState(mode: .meeting, since: clock.now(), meetingNote: note.path), participants: note.participants)
        openInObsidian(note.path)
        return nil
    }

    private func apply(_ next: ModeState, participants: [String]) {
        let previous = state.mode
        state = next
        self.participants = participants
        if previous == .focus, next.mode != .focus {
            runShortcut(settings.focusOffShortcut)
        }
        if next.mode == .focus, previous != .focus {
            runShortcut(settings.focusOnShortcut)
        }
        scheduleFocusEnd()
        save(next)
    }

    private func save(_ state: ModeState) {
        guard let root = settings.vaultURL else { return }
        Task {
            let result = await Task.detached { Result { try StateStore(vaultRoot: root).setMode(state) } }.value
            if case .failure(let error) = result {
                show("モードを保存できませんでした（\(error)）")
            }
        }
    }

    private func scheduleFocusEnd() {
        focusEndTimer?.invalidate()
        focusEndTimer = nil
        guard let remaining = state.focusRemaining(now: clock.now()), remaining > 0 else { return }
        let timer = Timer(timeInterval: remaining, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.onFocusEnded?() }
        }
        RunLoop.main.add(timer, forMode: .common)
        focusEndTimer = timer
    }

    /// ショートカットアプリのショートカットを、名前で実行する（macOS の集中モードの切り替えに使う）。
    private func runShortcut(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/shortcuts")
        process.arguments = ["run", name]
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            Task { @MainActor in
                if status != 0 {
                    self?.show("ショートカット「\(name)」を実行できませんでした")
                }
            }
        }
        do {
            try process.run()
        } catch {
            show("ショートカット「\(name)」を実行できませんでした")
        }
    }

    private func openInObsidian(_ path: String) {
        guard let root = settings.vaultURL else { return }
        var components = URLComponents()
        components.scheme = "obsidian"
        components.host = "open"
        components.queryItems = [
            URLQueryItem(name: "vault", value: root.lastPathComponent),
            URLQueryItem(name: "file", value: path),
        ]
        if let url = components.url {
            NSWorkspace.shared.open(url)
        }
    }

    private func show(_ text: String) {
        message = text
        Task {
            try? await Task.sleep(for: .seconds(5))
            if message == text { message = nil }
        }
    }

    nonisolated private static func read(_ root: URL) throws -> (ModeState?, [String]) {
        let state = try StateStore(vaultRoot: root).mode()
        let participants = try state?.meetingNote.map { try Vault(root: root).participants(in: $0) } ?? []
        return (state, participants)
    }
}
