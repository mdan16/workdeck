import AppKit
import WorkdeckCore

/// クリップボードが変わった時刻を覚える。macOS はコピーの時刻を持たないため、変更回数を定期的に見る。
///
/// 中身を読むのは、受け箱パネルを開いたときだけにする。
@MainActor
final class ClipboardWatcher {
    private let pasteboard = NSPasteboard.general
    private let clock: any WorkdeckClock
    private var seenChangeCount: Int
    private var lastChange: (count: Int, at: Date)?
    private var timer: Timer?

    init(clock: any WorkdeckClock) {
        self.clock = clock
        // 起動前にコピーされたものは、いつコピーされたかわからないので候補にしない
        seenChangeCount = pasteboard.changeCount
    }

    func start() {
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 0.25
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// 最後のコピーが今も残っていれば、その文字列と時刻。
    func latestCopy() -> (text: String, copiedAt: Date)? {
        poll()
        guard let lastChange, lastChange.count == pasteboard.changeCount,
              let text = pasteboard.string(forType: .string)
        else { return nil }
        return (text, lastChange.at)
    }

    private func poll() {
        let count = pasteboard.changeCount
        guard count != seenChangeCount else { return }
        seenChangeCount = count
        lastChange = (count, clock.now())
    }
}
