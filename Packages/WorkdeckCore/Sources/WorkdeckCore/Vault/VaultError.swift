public enum VaultError: Error, Equatable, Sendable {
    case vaultNotFound
    case pathOutsideVault(String)
    case fileNotFound(String)
    case notUTF8(String)
    case taskNotFound(blockID: String, path: String)
    case duplicateBlockID(String, path: String)
    case notATask(line: Int, path: String)
    /// 指定した行が、読んだときから変わっている（外部で編集された）。
    case lineChanged(line: Int, path: String)
    case blockIDExhausted
    case coordination(String)
}
