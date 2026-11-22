import Foundation

/// `NSFileCoordinator` を通したファイルの読み書き。iCloud 同期や他のアプリとの衝突を避ける。
struct CoordinatedFileAccess: Sendable {
    /// ファイルがなければ nil。
    func read(_ url: URL) throws -> Data? {
        var result: Result<Data?, Error> = .success(nil)
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
            result = Result { try Self.contents(of: url) }
        }
        if let coordinationError {
            throw VaultError.coordination(coordinationError.localizedDescription)
        }
        return try result.get()
    }

    /// 書き込みの協調の中で読み直し、`transform` の結果を書く。
    /// 読んでから書くまで他の協調された書き込みは入らない。`transform` が nil を返したら書かない。
    func modify(_ url: URL, _ transform: (Data?) throws -> Data?) throws {
        var result: Result<Void, Error> = .success(())
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { url in
            result = Result {
                let current = try Self.contents(of: url)
                if let updated = try transform(current), updated != current {
                    try updated.write(to: url, options: .atomic)
                }
            }
        }
        if let coordinationError {
            throw VaultError.coordination(coordinationError.localizedDescription)
        }
        try result.get()
    }

    private static func contents(of url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }
}
