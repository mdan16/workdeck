/// タスクに付ける 🆔 の値を作る。TaskForge と同じく、英小文字と数字の8文字。
public struct TaskIDGenerator: Sendable {
    static let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
    static let maxAttempts = 1000
    static let length = 8

    private let candidate: @Sendable () -> String

    public init() {
        candidate = {
            String((0..<Self.length).map { _ in Self.alphabet.randomElement()! })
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
        throw VaultError.idExhausted
    }
}
