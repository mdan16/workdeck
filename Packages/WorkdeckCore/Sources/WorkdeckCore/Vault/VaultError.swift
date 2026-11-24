public enum VaultError: Error, Equatable, Sendable {
    case vaultNotFound
    case pathOutsideVault(String)
    case fileNotFound(String)
    case notUTF8(String)
    case taskNotFound(taskID: String, path: String)
    case duplicateID(String, path: String)
    case notATask(line: Int, path: String)
    /// 指定した行が、読んだときから変わっている（外部で編集された）。
    case lineChanged(line: Int, path: String)
    case idExhausted
    case coordination(String)
}
