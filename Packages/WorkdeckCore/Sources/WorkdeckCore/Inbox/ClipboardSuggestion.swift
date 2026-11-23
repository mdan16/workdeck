import Foundation

/// チャットのメッセージリンク（Teams・Slack）を見分ける。
public enum ChatLink {
    /// テキスト全体が Teams・Slack の URL 1つなら、短い表示名のリンクにする。
    public static func link(from text: String) -> Link? {
        let trimmed = text.trimmingWhitespace
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace),
              let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              let label = label(forHost: host)
        else { return nil }
        // 括弧があると Markdown のリンクが途中で切れるため、エンコードしておく
        let url = trimmed
            .replacingOccurrences(of: "(", with: "%28")
            .replacingOccurrences(of: ")", with: "%29")
        return Link(label: label, url: url)
    }

    private static func label(forHost host: String) -> String? {
        func matches(_ domain: String) -> Bool {
            host == domain || host.hasSuffix("." + domain)
        }
        if matches("teams.microsoft.com") || matches("teams.live.com") || matches("teams.cloud.microsoft") {
            return "Teams"
        }
        if matches("slack.com") {
            return "Slack"
        }
        return nil
    }
}

/// 受け箱パネルを開いたときに、クリップボードから入れる候補。
public enum ClipboardSuggestion: Equatable, Sendable {
    /// チャットのリンク。添付する。
    case link(Link, copiedAt: Date)
    /// リンクではない文章。タイトルの候補にする。
    case title(String)

    public static let maxAge: TimeInterval = 60

    /// コピーから `maxAge` 以内のものだけを候補にする。チャット以外の URL は候補にしない。
    public static func make(text: String, copiedAt: Date, now: Date) -> ClipboardSuggestion? {
        let age = now.timeIntervalSince(copiedAt)
        guard age >= 0, age <= maxAge else { return nil }

        if let link = ChatLink.link(from: text) {
            return .link(link, copiedAt: copiedAt)
        }
        guard let line = text.split(whereSeparator: \.isNewline)
            .map({ String($0).trimmingWhitespace })
            .first(where: { !$0.isEmpty }),
            !looksLikeURL(line)
        else { return nil }
        return .title(line)
    }

    private static func looksLikeURL(_ text: String) -> Bool {
        guard !text.contains(where: \.isWhitespace), let components = URLComponents(string: text) else { return false }
        return components.scheme != nil && components.host != nil
    }
}

/// 「12秒前にコピー」。
public func copiedAgoLabel(copiedAt: Date, now: Date) -> String {
    let seconds = max(0, Int(now.timeIntervalSince(copiedAt)))
    return seconds < 60 ? "\(seconds)秒前にコピー" : "\(seconds / 60)分前にコピー"
}
