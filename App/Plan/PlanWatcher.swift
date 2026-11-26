import Foundation
import WorkdeckCore

/// 今日の計画（`## 予定`）の、会議と集中ブロックの始まりに声をかける。確認枠は ReplyCheckWatcher が扱う。
@MainActor
final class PlanWatcher {
    private let settings: AppSettings
    private let mode: ModeController
    private let timer: TimerController
    private let nudge: NudgeController
    private let clock: any WorkdeckClock
    private var refresh: Timer?
    /// 声をかけた予定（日付と開始時刻とタイトル）。同じ予定に何度も声をかけないため。
    private var notified: Set<String> = []

    init(settings: AppSettings, mode: ModeController, timer: TimerController, nudge: NudgeController, clock: any WorkdeckClock) {
        self.settings = settings
        self.mode = mode
        self.timer = timer
        self.nudge = nudge
        self.clock = clock
    }

    func start() {
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        refresh = timer
        check()
    }

    private func check() {
        guard let root = settings.vaultURL else { return }
        let now = clock.now()
        let today = TaskDate(date: now, calendar: .current)
        let location = DailyNoteLocation.load(vaultRoot: root)
        Task {
            let result = await Task.detached { Result { try Vault(root: root).dayPlan(on: today, location: location) } }.value
            guard case .success(let plan?) = result else { return }
            for entry in plan.starting(at: ClockTime(date: now, calendar: .current)) {
                let key = "\(today) \(entry.range.start.label) \(entry.title)"
                guard !notified.contains(key) else { continue }
                notified.insert(key)
                offer(entry)
            }
        }
    }

    private func offer(_ entry: ScheduleEntry) {
        let time = entry.range.start.label
        switch entry.kind {
        case .focus(let id, let path, let title):
            if timer.session?.taskID == id, mode.mode == .focus { return }
            nudge.show("\(time) 集中ブロック：\(title) を始めますか？", actions: [
                NudgeController.Action(title: "始める") { [weak self] in
                    self?.nudge.hide()
                    self?.startFocus(taskID: id, path: path, minutes: entry.range.minutes)
                },
            ])
        case .meeting(let name):
            if mode.mode == .meeting { return }
            nudge.show("\(time) 会議：\(name) を始めますか？", actions: [
                NudgeController.Action(title: "会議モードにする") { [weak self] in
                    self?.nudge.hide()
                    Task { await self?.mode.startMeeting(titled: name) }
                },
            ])
        case .checkSlot, .lunch:
            break
        }
    }

    /// 集中ブロックのタスクの計測を始めて、ブロックの長さで集中モードにする。
    private func startFocus(taskID: String, path: String, minutes: Int) {
        guard let root = settings.vaultURL else { return }
        let clock = clock
        Task {
            let result = await Task.detached {
                Result { try Vault(root: root, clock: clock).tasks(in: path).first { $0.task.taskID == taskID } }
            }.value
            guard case .success(let task?) = result else {
                nudge.show("集中ブロックのタスクが見つかりませんでした", actions: [])
                return
            }
            if await timer.begin(task) == nil {
                mode.startFocus(minutes: minutes)
            }
        }
    }
}
