import Foundation
import WorkdeckCore

/// `Fixtures/TestVault` を一時フォルダにコピーしたもの。Fixtures 自体は変更しない。
final class TempVault {
    static let fixtureRoot = URL(filePath: #filePath)
        .deletingLastPathComponent()  // Support
        .deletingLastPathComponent()  // WorkdeckCoreTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // WorkdeckCore
        .deletingLastPathComponent()  // Packages
        .deletingLastPathComponent()  // リポジトリのルート
        .appending(path: "Fixtures/TestVault")

    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appending(path: "workdeck-tests-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: Self.fixtureRoot, to: root)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    /// 2026-11-23 に固定した時計を使う。
    func vault(idGenerator: BlockIDGenerator = BlockIDGenerator()) -> Vault {
        Vault(root: root, clock: FixedClock(Self.fixedNow), calendar: Self.calendar, idGenerator: idGenerator)
    }

    func data(_ path: String) throws -> Data {
        try Data(contentsOf: root.appending(path: path))
    }

    func text(_ path: String) throws -> String {
        String(decoding: try data(path), as: UTF8.self)
    }

    /// 外部のアプリ（Obsidian や TaskForge）による書き込みの代わり。
    func writeExternally(_ path: String, _ text: String) throws {
        try Data(text.utf8).write(to: root.appending(path: path))
    }

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }()

    static let fixedNow: Date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 9))!

    static let fixturePaths = ["Inbox.md", "Projects/demo-project.md", "Daily/2026-11-23.md"]

    static func fixtureSnapshot() throws -> [String: Data] {
        try Dictionary(uniqueKeysWithValues: fixturePaths.map {
            ($0, try Data(contentsOf: fixtureRoot.appending(path: $0)))
        })
    }
}

/// 決まった順に候補を返す ID 生成器（衝突時の作り直しの確認用）。
final class SequenceCandidates: @unchecked Sendable {
    private var remaining: [String]
    private let lock = NSLock()

    init(_ candidates: [String]) {
        remaining = candidates
    }

    var generator: BlockIDGenerator {
        BlockIDGenerator { [self] in
            lock.withLock { remaining.removeFirst() }
        }
    }
}
