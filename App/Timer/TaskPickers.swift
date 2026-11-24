import Foundation
import WorkdeckCore

/// 計測するタスクと会議メモを選ぶパネル。
@MainActor
enum Pickers {
    static func task(settings: AppSettings, timer: TimerController, clock: any WorkdeckClock) -> ListPickerController<LocatedTask> {
        ListPickerController(.init(
            placeholder: "計測するタスクを探す",
            hint: "↑↓で選ぶ　Enterで計測を始める　Escで閉じる",
            emptyText: "タスクが見つかりません",
            load: {
                let root = try vaultRoot(settings)
                return try await load { try Vault(root: root, clock: clock).allTasks() }
            },
            row: { located in
                let note = noteName(located.path)
                let detail = located.task.scheduled.map { "⏳ \($0)　\(note)" } ?? note
                return PickerRow(title: located.task.title, detail: detail)
            },
            filter: { tasks, query in
                TaskPicker.candidates(from: tasks, today: TaskDate(date: clock.now(), calendar: .current), query: query)
            },
            choose: { located in
                await timer.begin(located)
            }
        ))
    }

    /// 参加者を書いた会議メモを選び、会議モードにする。
    static func meetingNote(settings: AppSettings, mode: ModeController) -> ListPickerController<MeetingNote> {
        ListPickerController(.init(
            placeholder: "会議メモを探す",
            hint: "frontmatter に participants か 参加者 を書いたノート　Enterで会議モードにする",
            emptyText: "参加者を書いた会議メモがありません",
            load: {
                let root = try vaultRoot(settings)
                return try await load {
                    try Vault(root: root).meetingNotes().map { MeetingNote(path: $0.path, participants: $0.participants) }
                }
            },
            row: { note in
                PickerRow(title: noteName(note.path), detail: note.participants.joined(separator: "、"))
            },
            filter: { notes, query in
                let words = query.lowercased().split(whereSeparator: \.isWhitespace)
                return notes.filter { note in words.allSatisfy { note.path.lowercased().contains($0) } }
            },
            choose: { note in
                await mode.startMeeting(note)
            }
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

struct MeetingNote: Sendable, Equatable {
    var path: String
    var participants: [String]
}
