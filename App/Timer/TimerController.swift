import Foundation
import Observation
import WorkdeckCore

/// タイマーの状態と、小窓に出す対応待ちの件数。ファイルの読み書きはメインスレッドの外で行う。
@MainActor
@Observable
final class TimerController {
    private(set) var session: TimerSession?
    private(set) var waitingCount = 0
    /// 小窓に数秒だけ出す文言。
    private(set) var message: Message?

    struct Message: Equatable {
        var text: String
        var isError: Bool
    }

    private let settings: AppSettings
    private let clock: any WorkdeckClock
    @ObservationIgnored private var refreshTimer: Timer?
    @ObservationIgnored private var messageTask: Task<Void, Never>?

    init(settings: AppSettings, clock: any WorkdeckClock) {
        self.settings = settings
        self.clock = clock
    }

    func start() {
        reload()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    /// state.json と Vault を読み直す（他のアプリでの変更や、Vault の切り替えを反映する）。
    func reload() {
        guard let root = settings.vaultURL else {
            session = nil
            waitingCount = 0
            return
        }
        let workTimer = makeWorkTimer(root)
        let clock = clock
        Task {
            let result = await Task.detached {
                Result {
                    let session = try workTimer.current()
                    let open = try Vault(root: root, clock: clock).allTasks()
                        .filter { $0.task.status == .open }
                        .compactMap(\.task.blockID)
                    let checks = try StateStore(vaultRoot: root).checks()
                    return (session, dueCheckCount(checks: checks, openBlockIDs: Set(open), now: clock.now()))
                }
            }.value
            switch result {
            case .success(let (session, count)):
                self.session = session
                waitingCount = count
            case .failure(let error):
                show("読み込めませんでした（\(error)）", isError: true)
            }
        }
    }

    /// 計測を始める。始められなかったときは、その理由を返す（タスクを選ぶパネルにも出すため）。
    @discardableResult
    func begin(_ task: LocatedTask) async -> String? {
        guard let root = settings.vaultURL else { return "Vaultのフォルダが未設定です" }
        let workTimer = makeWorkTimer(root)
        let result = await Task.detached { Result { try workTimer.start(task) } }.value
        switch result {
        case .success(let started):
            session = started.session
            if started.previous == .tooShort {
                show("1分未満のため、前のタスクは記録しませんでした", isError: false)
            }
            return nil
        case .failure(WorkTimerError.dailyNoteMissing(let path)):
            let text = "今日のデイリーノート（\(path)）がありません。Obsidianで作ってから始めてください"
            show(text, isError: true)
            return text
        case .failure(WorkTimerError.inMeeting):
            let text = "会議モードの間は計測できません"
            show(text, isError: true)
            return text
        case .failure(let error):
            let text = "計測を始められませんでした（\(error)）"
            show(text, isError: true)
            return text
        }
    }

    func stop() {
        guard let root = settings.vaultURL else { return }
        let workTimer = makeWorkTimer(root)
        Task {
            let result = await Task.detached { Result { try workTimer.stop() } }.value
            switch result {
            case .success(let outcome):
                session = nil
                if outcome == .tooShort {
                    show("1分未満のため記録しませんでした", isError: false)
                }
            case .failure(let error):
                show("記録できませんでした（\(error)）", isError: true)
            }
        }
    }

    private func makeWorkTimer(_ root: URL) -> WorkTimer {
        WorkTimer(vaultRoot: root, clock: clock)
    }

    private func show(_ text: String, isError: Bool) {
        message = Message(text: text, isError: isError)
        messageTask?.cancel()
        messageTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { message = nil }
        }
    }
}
