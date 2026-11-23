import Foundation
import WorkdeckCore

func date(_ string: String) -> TaskDate {
    TaskDate(string)!
}

/// テストの中で進められる時計。
final class TestClock: WorkdeckClock, @unchecked Sendable {
    private var current: Date
    private let lock = NSLock()

    init(_ date: Date = TempVault.fixedNow) {
        current = date
    }

    func now() -> Date {
        lock.withLock { current }
    }

    func advance(minutes: Double) {
        lock.withLock { current += minutes * 60 }
    }
}
