import Foundation
import Observation
import WorkdeckCore

@MainActor
@Observable
final class InboxPanelModel {
    enum Status: Equatable {
        case none
        case error(String)
        /// 入力欄の下に出す案内。
        case note(String)
        case saving
        case saved
    }

    /// パネル内でキー入力を受ける場所。受け箱の入力欄の中は `form.focus` が決める。
    enum Field: Equatable {
        case form(InboxForm.Field)
        /// モードごとのタスクの一覧（↑↓で選ぶ）
        case board
        /// 集中モードの集中する長さ（← → で選ぶ）
        case focusLength
        /// 集中する長さの「自由…」の入力欄
        case focusMinutes
        /// 集中モードの「次の1手」
        case nextStep
        /// 会議モードの会議の名前
        case meetingTitle
    }

    var form = InboxForm()
    /// 一覧か「次の1手」か会議の名前にいるとき。nil なら受け箱の入力欄。
    var boardFocus: Field? {
        didSet { board.showsAllToday = boardFocus == .board }
    }
    var nextStepFocusRequest = 0
    var meetingTitleFocusRequest = 0
    var status: Status = .none
    var needsVault = false
    /// 増えるたびにタイトル欄へフォーカスを移す。
    var titleFocusRequest = 0

    let clock: any WorkdeckClock
    let board: BoardModel

    init(clock: any WorkdeckClock, board: BoardModel) {
        self.clock = clock
        self.board = board
    }

    var focus: Field {
        boardFocus ?? .form(form.focus)
    }

    /// Tab で巡る順番。一覧は選べるタスクがあるとき、「次の1手」は集中モードで計測中のとき、会議の名前は会議モードのときだけ入る。
    var focusOrder: [Field] {
        var order = form.focusOrder.map(Field.form)
        if !needsVault, !board.selectable.isEmpty {
            order.append(.board)
        }
        if !needsVault, board.mode.mode == .focus {
            order.append(.focusLength)
            if board.customFocusSelected {
                order.append(.focusMinutes)
            }
        }
        if !needsVault, board.mode.mode == .focus, board.timer.session != nil {
            order.append(.nextStep)
        }
        if !needsVault, board.mode.mode == .meeting {
            order.append(.meetingTitle)
        }
        return order
    }

    func moveFocus(backward: Bool) {
        let order = focusOrder
        let index = order.firstIndex(of: focus) ?? 0
        let next = order[(index + (backward ? order.count - 1 : 1)) % order.count]
        if case .form(let field) = next {
            boardFocus = nil
            form.setFocus(field)
        } else {
            boardFocus = next
        }
    }

    func reset(form: InboxForm, needsVault: Bool) {
        self.form = form
        self.needsVault = needsVault
        boardFocus = nil
        status = .none
    }
}
