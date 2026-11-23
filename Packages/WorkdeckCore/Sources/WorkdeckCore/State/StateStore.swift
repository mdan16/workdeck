import Foundation

public enum StateStoreError: Error, Equatable, Sendable {
    /// 既存の state.json が読めない。上書きして消さないよう、書き込みを止める。
    case invalidJSON
}

/// Vault 内の `.workdeck/state.json`。アプリ専用の情報をブロックIDと結びつけて保存する。
///
/// 書き込むときは読み直してから必要な項目だけを変え、知らない項目は残す。
///
/// ```json
/// { "checks": { "t9c21": { "due": "2026-11-23T13:00:00+09:00" } } }
/// ```
public struct StateStore: Sendable {
    public static let path = ".workdeck/state.json"

    public let url: URL
    private let timeZone: TimeZone
    private let access = CoordinatedFileAccess()

    public init(vaultRoot: URL, timeZone: TimeZone = .current) {
        url = vaultRoot.standardizedFileURL.appending(path: Self.path)
        self.timeZone = timeZone
    }

    /// 返信確認の時刻。
    public func checkDue(blockID: String) throws -> Date? {
        guard let data = try access.read(url) else { return nil }
        let root = try Self.object(data)
        let checks = root["checks"] as? [String: Any]
        let entry = checks?[blockID] as? [String: Any]
        return (entry?["due"] as? String).flatMap { formatter.date(from: $0) }
    }

    public func setCheck(blockID: String, due: Date) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try access.modify(url) { data in
            var root = try data.map(Self.object) ?? [:]
            var checks = root["checks"] as? [String: Any] ?? [:]
            var entry = checks[blockID] as? [String: Any] ?? [:]
            entry["due"] = formatter.string(from: due)
            checks[blockID] = entry
            root["checks"] = checks
            var output = try JSONSerialization.data(
                withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            output.append(0x0A)
            return output
        }
    }

    private var formatter: ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = timeZone
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StateStoreError.invalidJSON
        }
        return object
    }
}
