/// `t` ＋ 英小文字・数字4文字のブロックIDを作る（`^` は含まない）。
public struct BlockIDGenerator: Sendable {
    static let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
    static let maxAttempts = 1000

    private let candidate: @Sendable () -> String

    public init() {
        candidate = {
            "t" + String((0..<4).map { _ in Self.alphabet.randomElement()! })
        }
    }

    /// テスト用。候補の出し方を差し替える。
    public init(candidate: @escaping @Sendable () -> String) {
        self.candidate = candidate
    }

    public func generate(avoiding existing: Set<String>) throws -> String {
        for _ in 0..<Self.maxAttempts {
            let id = candidate()
            if !existing.contains(id) {
                return id
            }
        }
        throw VaultError.blockIDExhausted
    }
}
