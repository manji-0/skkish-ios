import CoreGraphics
import Testing
@testable import SkkishCore

/// 1マスを100×100とした、SKKモードのかなフリック面での指の操作。
@Suite struct PressTrackerTests {
    private static let layout = KeyLayout(LayoutContext(settings: .init()))
    private var tracker = PressTracker<Int>(keys: layout.keys, frames: layout.keys.map {
        CGRect(x: $0.x * 100, y: $0.y * 100, width: $0.width * 100, height: $0.height * 100)
    })

    private func center(_ label: String) -> CGPoint {
        let key = Self.layout.keys.first { $0.tap.label == label }!
        return CGPoint(x: (key.x + key.width / 2) * 100, y: (key.y + key.height / 2) * 100)
    }
    private func kana(_ text: String) -> KeyCommand { .input(.kana(text)) }

    @Test(arguments: [(0.0, 0.0, "た"), (-40, 5, "ち"), (5, -40, "つ"), (40, -5, "て"), (-5, 40, "と"), (-10, 10, "た")])
    mutating func movementDecidesTheFlick(dx: Double, dy: Double, expected: String) {
        let start = center("た")
        #expect(tracker.began(1, at: start) == [])
        tracker.moved(1, to: CGPoint(x: start.x + dx, y: start.y + dy))
        #expect(tracker.ended(1) == kana(expected))
    }

    @Test mutating func repeatedKeyIsNotTypedAgainWhenReleased() {
        let backspace = KeyCommand.input(.backspace)
        _ = tracker.began(1, at: center("⌫"))
        #expect(tracker.repeated(1) == backspace)
        #expect(tracker.repeated(1) == backspace)
        // 離す前に次のキーを押しても、余分に消さない。
        #expect(tracker.began(2, at: center("か")) == [])
        #expect(tracker.ended(1) == nil)
        #expect(tracker.repeated(1) == nil)
        #expect(tracker.ended(2) == kana("か"))
        _ = tracker.began(3, at: center("⌫"))
        #expect(tracker.ended(3) == backspace)
    }

    /// 変換開始のキーを離す前に最初の文字を打っても、その文字から変換になる。
    @Test mutating func overlappingTapsAreTypedInOrder() {
        _ = tracker.began(1, at: center("▽変換"))
        #expect(tracker.began(2, at: center("か")) == [.input(.startConversion)])
        #expect(tracker.began(3, at: center("な")) == [kana("か")])
        #expect(tracker.ended(1) == nil)
        #expect(tracker.ended(2) == nil)
        #expect(tracker.ended(3) == kana("な"))
    }
}
