import Foundation

/// 外部のコマンドを実行する。
///
/// `Process` は引数や環境変数を、濁点を分けた形（NFD。「ド」→「ト」＋「゛」）に変えて渡す。
/// ショートカットの名前などは一致しなくなるため、`posix_spawn` で UTF-8 のまま渡す。
public enum ProcessRunner {
    /// 実行して終わるまで待ち、終了コードを返す。シグナルで終わったら -1。
    public static func run(_ path: String, _ arguments: [String]) async throws -> Int32 {
        let pid = try spawn(path, arguments)
        return await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                var status: Int32 = 0
                while waitpid(pid, &status, 0) == -1, errno == EINTR {}
                let exited = status & 0x7f == 0
                continuation.resume(returning: exited ? (status >> 8) & 0xff : -1)
            }
        }
    }

    private static func spawn(_ path: String, _ arguments: [String]) throws -> pid_t {
        let argv: [UnsafeMutablePointer<CChar>?] = ([path] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        let result = posix_spawn(&pid, path, nil, nil, argv, environ)
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: result) ?? .EINVAL) }
        return pid
    }
}
