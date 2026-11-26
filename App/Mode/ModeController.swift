import AppKit
import Observation
import WorkdeckCore

/// 今のモードと、切り替えたときの動き。
///
/// - 集中：設定したショートカット（ショートカットアプリ）で通知を止め、選んだ長さ（既定は設定の長さ）を数える。計測中でなければタスクを選ぶ
/// - 会議：作業のタイマーを止める。会議メモと名前は会議モードの間に選べる。抜けたら `## 作業時間` に `#会議` 付きで記録する
/// - 締め：タイマーを止める
@MainActor
@Observable
final class ModeController {
    private(set) var state: ModeState
    /// 失敗したときに小窓に出す文言。
    private(set) var message: String?

    private let settings: AppSettings
    private let timer: TimerController
    private let clock: any WorkdeckClock
    /// 集中する長さが終わったとき。
    @ObservationIgnored var onFocusEnded: (() -> Void)?
    /// モードが変わったとき（集中・会議が終わったら、待たせていた返信確認を出すため）。
    @ObservationIgnored var onModeChanged: ((WorkMode) -> Void)?
    /// 集中モードにしたが計測中のタスクがないとき。
    @ObservationIgnored var onNeedsTask: (() -> Void)?
    @ObservationIgnored private var focusEndTimer: Timer?
    @ObservationIgnored private var saving: Task<Void, Never>?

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
            let result = await Task.detached { Result { try StateStore(vaultRoot: root).mode() } }.value
            if case .success(let state?) = result {
                self.state = state
                scheduleFocusEnd()
            }
        }
    }

    /// モードを切り替える。会議モードには、今日のデイリーノートがあるときだけ入る。
    func select(_ mode: WorkMode) {
        guard mode != state.mode else { return }
        switch mode {
        case .meeting:
            Task { await startMeeting(titled: nil) }
        case .focus:
            startFocus(minutes: settings.defaultFocusMinutes)
            if timer.session == nil {
                onNeedsTask?()
            }
        case .closing:
            apply(ModeState(mode: .closing, since: clock.now()))
            timer.stop()
        case .normal:
            apply(ModeState(mode: .normal, since: clock.now()))
        }
    }

    /// 集中モードにする（集中ブロックから始めるときは、ブロックの長さを渡す）。すでに集中モードなら長さだけ変える。
    func startFocus(minutes: Int) {
        if state.mode == .focus {
            setFocusMinutes(minutes)
        } else {
            apply(ModeState(mode: .focus, since: clock.now(), focusMinutes: minutes))
        }
    }

    /// 集中する長さを変える。始めた時刻から、その長さで数え直す。
    func setFocusMinutes(_ minutes: Int) {
        guard state.mode == .focus, WorkMode.focusMinutesRange.contains(minutes) else { return }
        var next = state
        next.focusMinutes = minutes
        state = next
        scheduleFocusEnd()
        save(next)
    }

    /// 作業のタイマーを止めてから会議モードにする。`title` があれば会議の名前にする（計画の会議から始めるとき）。
    func startMeeting(titled title: String?) async {
        guard state.mode != .meeting else { return }
        guard let root = settings.vaultURL else { return }
        let clock = clock
        let result = await Task.detached { Result { try MeetingLog(vaultRoot: root, clock: clock).start() } }.value
        switch result {
        case .success(let stopped):
            var next = ModeState(mode: .meeting, since: clock.now())
            next.meetingTitle = title
            apply(next)
            timer.reload()
            if stopped == .tooShort {
                show("1分未満のため、作業は記録しませんでした")
            }
        case .failure(WorkTimerError.dailyNoteMissing(let path)):
            show("今日のデイリーノート（\(path)）がありません。Obsidianで作ってから始めてください")
        case .failure(let error):
            show("会議モードにできませんでした（\(error)）")
        }
    }

    /// 会議メモを選ぶ。メモは Obsidian で開く。
    func chooseMeetingNote(_ path: String) async -> String? {
        guard state.mode == .meeting else { return "会議モードではありません" }
        var next = state
        next.meetingNote = path
        state = next
        save(next)
        openInObsidian(path)
        return nil
    }

    /// 会議の名前を付ける。空なら消す。
    func setMeetingTitle(_ title: String) {
        guard state.mode == .meeting else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var next = state
        next.meetingTitle = trimmed.isEmpty ? nil : trimmed
        state = next
        save(next)
    }

    private func apply(_ next: ModeState) {
        let previous = state
        state = next
        if previous.mode != next.mode {
            onModeChanged?(next.mode)
        }
        if previous.mode == .focus, next.mode != .focus {
            runShortcut(settings.focusOffShortcut)
        }
        if next.mode == .focus, previous.mode != .focus {
            runShortcut(settings.focusOnShortcut)
        }
        if previous.mode == .meeting, next.mode != .meeting {
            recordMeeting(previous)
        }
        scheduleFocusEnd()
        save(next)
    }

    private func recordMeeting(_ meeting: ModeState) {
        guard let root = settings.vaultURL else { return }
        let clock = clock
        Task {
            let result = await Task.detached { Result { try MeetingLog(vaultRoot: root, clock: clock).finish(meeting) } }.value
            switch result {
            case .success(nil):
                show("1分未満のため、会議は記録しませんでした")
            case .success:
                break
            case .failure(let error):
                show("会議を記録できませんでした（\(error)）")
            }
        }
    }

    /// 続けて変えたときに、前の保存があとから終わって新しい値を上書きしないよう、保存は順番に行う。
    private func save(_ state: ModeState) {
        guard let root = settings.vaultURL else { return }
        let previous = saving
        saving = Task {
            await previous?.value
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
}
