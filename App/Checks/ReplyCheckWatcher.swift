import Foundation
import Observation
import WorkdeckCore

/// 時刻が来た返信確認を見張る。新しく浮上したものがあれば声をかける。
///
/// 集中・会議モードの間は浮上させず、モードが終わったときにまとめて出す。
@MainActor
@Observable
final class ReplyCheckWatcher {
    /// 浮上している返信確認の数（小窓の「待ち」）。
    private(set) var surfacedCount = 0
    /// 時刻は来たが、集中・会議モードなので待たせている数。
    private(set) var heldCount = 0

    private let settings: AppSettings
    private let mode: ModeController
    private let clock: any WorkdeckClock
    /// 新しく浮上した返信確認があるとき（件数）。
    @ObservationIgnored var onSurfaced: ((Int) -> Void)?
    @ObservationIgnored private var timer: Timer?
    /// 声をかけた返信確認（ID と時刻）。同じものに何度も声をかけないため。
    @ObservationIgnored private var notified: Set<String> = []

    init(settings: AppSettings, mode: ModeController, clock: any WorkdeckClock) {
        self.settings = settings
        self.mode = mode
        self.clock = clock
    }

    func start() {
        refresh()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() {
        guard let root = settings.vaultURL else {
            surfacedCount = 0
            heldCount = 0
            return
        }
        let clock = clock
        Task {
            let result = await Task.detached {
                Result {
                    let tasks = try Vault(root: root, clock: clock).allTasks()
                    let checks = try StateStore(vaultRoot: root).replyChecks()
                    return DisplayRules.dueChecks(tasks, checks: checks, now: clock.now())
                }
            }.value
            guard case .success(let due) = result else { return }
            let holding = mode.mode.holdsReplyChecks
            heldCount = holding ? due.count : 0
            surfacedCount = holding ? 0 : due.count
            guard !holding else { return }

            let keys = Set(due.map { "\($0.task.task.taskID ?? "")@\($0.due.timeIntervalSince1970)" })
            let fresh = keys.subtracting(notified)
            notified = keys
            if !fresh.isEmpty {
                onSurfaced?(due.count)
            }
        }
    }
}
