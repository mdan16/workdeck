import AppKit
import SwiftUI

/// 前面のアプリをアクティブにしたまま、最初のクリックでボタンが反応するようにする。
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
