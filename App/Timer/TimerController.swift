import Foundation
import Observation
import WorkdeckCore

/// タイマーの状態と、小窓に出す対応待ちの件数。ファイルの読み書きはメインスレッドの外で行う。
@MainActor
@Observable
final class TimerController {
    private(set) var session: TimerSession?
    private(set) var waitingCount = 0
    /// 失敗したときに小窓に出す文言。
    private(set) var message: String?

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
                show("読み込めませんでした（\(error)）")
            }
        }
    }

    func begin(_ task: LocatedTask) {
        perform { try $0.start(task) }
    }

    func stop() {
        perform { timer in
            try timer.stop()
            return nil
        }
    }

    private func perform(_ operation: @escaping @Sendable (WorkTimer) throws -> TimerSession?) {
        guard let root = settings.vaultURL else { return }
        let workTimer = makeWorkTimer(root)
        Task {
            let result = await Task.detached { Result { try operation(workTimer) } }.value
            switch result {
            case .success(let session):
                self.session = session
            case .failure(let error):
                show("記録できませんでした（\(error)）")
            }
        }
    }

    private func makeWorkTimer(_ root: URL) -> WorkTimer {
        WorkTimer(vaultRoot: root, clock: clock)
    }

    private func show(_ text: String) {
        message = text
        messageTask?.cancel()
        messageTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { message = nil }
        }
    }
}
