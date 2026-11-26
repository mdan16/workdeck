import Foundation
import WorkdeckCore

/// 計測するタスクと会議メモを選ぶパネル。
@MainActor
enum Pickers {
    static func task(settings: AppSettings, timer: TimerController, clock: any WorkdeckClock) -> ListPickerController<LocatedTask> {
        ListPickerController(.init(
            placeholder: "計測するタスクを探す",
            hint: "↑↓で選ぶ　Enterで計測を始める　Escで閉じる",
            emptyText: { query in
                query.trimmingCharacters(in: .whitespaces).isEmpty ? "今日のタスクはありません。名前で探せます" : "タスクが見つかりません"
            },
            load: {
                let root = try vaultRoot(settings)
                let today = TaskDate(date: clock.now(), calendar: .current)
                return try await load {
                    let tasks = try Vault(root: root, clock: clock).allTasks()
                    let order = try StateStore(vaultRoot: root).todayOrder()
                    return TaskPicker.candidates(from: tasks, today: today, order: order)
                }
            },
            row: { located in
                let note = noteName(located.path)
                let detail = located.task.scheduled.map { "⏳ \($0)　\(note)" } ?? note
                return PickerRow(title: located.task.title, detail: detail)
            },
            filter: { tasks, query in
                TaskPicker.filter(tasks, today: TaskDate(date: clock.now(), calendar: .current), query: query)
            },
            choose: { located in
                await timer.begin(located)
            }
        ))
    }

    /// 会議モードの間に、会議メモを Vault のすべてのノートから選ぶ。
    static func meetingNote(settings: AppSettings, mode: ModeController) -> ListPickerController<String> {
        ListPickerController(.init(
            placeholder: "会議メモを探す",
            hint: "新しく更新したノートから　Enterで選んでObsidianで開く　Escで閉じる",
            emptyText: { _ in "ノートが見つかりません" },
            load: {
                let root = try vaultRoot(settings)
                return try await load { try Vault(root: root).notesByModified() }
            },
            row: { path in
                let folder = path.split(separator: "/").dropLast().joined(separator: "/")
                return PickerRow(title: noteName(path), detail: folder)
            },
            filter: { paths, query in
                let words = query.lowercased().split(whereSeparator: \.isWhitespace)
                return paths.filter { path in words.allSatisfy { path.lowercased().contains($0) } }
            },
            choose: { path in
                await mode.chooseMeetingNote(path)
            }
        ))
    }

    /// 締めで受け箱のタスクを移す先のノートを選ぶ（受け箱とデイリーノート以外）。
    static func destinationNote(settings: AppSettings, choose: @escaping @MainActor (String) async -> String?) -> ListPickerController<String> {
        ListPickerController(.init(
            placeholder: "移す先のノートを探す",
            hint: "新しく更新したノートから　Enterで移す　Escで閉じる",
            emptyText: { _ in "ノートが見つかりません" },
            load: {
                let root = try vaultRoot(settings)
                let location = DailyNoteLocation.load(vaultRoot: root)
                return try await load {
                    try Vault(root: root).notesByModified().filter { path in
                        path != Vault.inboxPath && (location.folder.isEmpty || !path.hasPrefix(location.folder + "/"))
                    }
                }
            },
            row: { path in
                let folder = path.split(separator: "/").dropLast().joined(separator: "/")
                return PickerRow(title: noteName(path), detail: folder)
            },
            filter: { paths, query in
                let words = query.lowercased().split(whereSeparator: \.isWhitespace)
                return paths.filter { path in words.allSatisfy { path.lowercased().contains($0) } }
            },
            choose: choose
        ))
    }

    static func noteName(_ path: String) -> String {
        let name = path.split(separator: "/").last.map(String.init) ?? path
        return name.hasSuffix(".md") ? String(name.dropLast(3)) : name
    }

    private static func vaultRoot(_ settings: AppSettings) throws -> URL {
        guard let root = settings.vaultURL else { throw PickerMessage("Vaultのフォルダが未設定です") }
        return root
    }

    /// メインスレッドの外で読む。
    private static func load<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        do {
            return try await Task.detached { try work() }.value
        } catch {
            throw PickerMessage("読み込めませんでした（\(error)）")
        }
    }
}
