import Foundation
import Observation
import WorkdeckCore

@MainActor
@Observable
final class InboxPanelModel {
    enum Status: Equatable {
        case none
        case error(String)
        case saving
        case saved
    }

    var form = InboxForm()
    var status: Status = .none
    var needsVault = false
    /// 増えるたびにタイトル欄へフォーカスを移す。
    var titleFocusRequest = 0

    let clock: any WorkdeckClock

    init(clock: any WorkdeckClock) {
        self.clock = clock
    }

    func reset(form: InboxForm, needsVault: Bool) {
        self.form = form
        self.needsVault = needsVault
        status = .none
    }
}
