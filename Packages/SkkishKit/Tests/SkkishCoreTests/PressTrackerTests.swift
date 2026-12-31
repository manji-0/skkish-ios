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
        #expect(tracker.moved(1, to: CGPoint(x: start.x + dx, y: start.y + dy)) == [])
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

    @Test mutating func slidingTheSpaceKeyMovesTheCursor() {
        let left = KeyCommand.input(.cursor(-1)), right = KeyCommand.input(.cursor(1))
        let start = center("空白")
        func point(_ dx: Double) -> CGPoint { CGPoint(x: start.x + dx, y: start.y + 3) }
        _ = tracker.began(1, at: start)
        #expect(tracker.moved(1, to: point(-17)) == [])
        #expect(tracker.moved(1, to: point(-18)) == [left])
        #expect(tracker.moved(1, to: point(-49)) == [left, left, left])
        #expect(tracker.selection(for: 1)?.option.command == left)
        // 戻した分だけ、逆に動く。
        #expect(tracker.moved(1, to: point(-28)) == [right, right])
        #expect(tracker.slideOffset(for: 1) == 1)
        // 端で止めている間は、最後の向きに動き続ける。
        #expect(tracker.repeated(1) == right)
        // 離しても、次のキーを押しても、空白は入らない。
        #expect(tracker.began(2, at: center("か")) == [])
        #expect(tracker.ended(2) == kana("か"))
        _ = tracker.began(3, at: start)
        #expect(tracker.moved(3, to: CGPoint(x: start.x, y: start.y + 40)) == [])
        #expect(tracker.ended(3) == .input(.space("　")))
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

    @Test mutating func holdingALetterStartsConversionFromIt() {
        func held(_ text: String) -> KeyCommand { .input(.startConversionWithKana(text)) }
        let ka = center("か"), up = CGPoint(x: ka.x, y: ka.y - 40)
        _ = tracker.began(1, at: ka)
        tracker.hold(1)
        #expect(tracker.selection(for: 1)?.option.label == "▽か")
        #expect(tracker.ended(1) == held("か"))
        // フリックした位置で止めてもよい。
        _ = tracker.began(1, at: ka)
        _ = tracker.moved(1, to: up)
        tracker.hold(1)
        #expect(tracker.ended(1) == held("く"))
        // 止めたあとで別の文字に動かすと、元の文字に戻しても取り消されたままになる。
        for (end, expected) in [(up, "く"), (ka, "か")] {
            _ = tracker.began(1, at: ka)
            tracker.hold(1)
            _ = tracker.moved(1, to: up)
            _ = tracker.moved(1, to: end)
            #expect(tracker.ended(1) == kana(expected))
        }
        // 移った先でもう一度止めれば、その文字から始まる。指の小さなぶれでは取り消さない。
        _ = tracker.began(1, at: ka)
        tracker.hold(1)
        _ = tracker.moved(1, to: up)
        tracker.hold(1)
        _ = tracker.moved(1, to: CGPoint(x: up.x + 5, y: up.y - 5))
        // 離す前に次のキーを押しても、変換の開始は失われない。
        #expect(tracker.began(2, at: ka) == [held("く")])
        #expect(tracker.ended(2) == kana("か"))
        // 変換を始められないキーは、長く押しても変わらない。
        _ = tracker.began(1, at: center("、"))
        tracker.hold(1)
        #expect(tracker.ended(1) == .input(.text("、")))
    }
}
