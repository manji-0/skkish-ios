import CoreGraphics
import Testing
@testable import SkkishCore

/// 1マスを100×100とした、SKKモードのかなフリック面での指の操作。
@Suite struct PressTrackerTests {
    private static let layout = KeyLayout(LayoutContext(settings: .init()))
    private var tracker = PressTracker<Int>(keys: layout.keys, frames: layout.keys.map {
        CGRect(x: $0.x * 100, y: $0.y * 100, width: $0.width * 100, height: $0.height * 100)
    }, form: layout.form)

    private func center(_ label: String) -> CGPoint {
        let key = Self.layout.keys.first { $0.tap.label == label }!
        return CGPoint(x: (key.x + key.width / 2) * 100, y: (key.y + key.height / 2) * 100)
    }
    private let start = KeyCommand.input(.startConversion)
    private func kana(_ text: String) -> KeyCommand { .input(.kana(text)) }

    @Test mutating func tappingSpaceAloneTypesSpace() {
        #expect(tracker.began(1, at: center("空白"), time: 0) == [])
        #expect(tracker.ended(1) == [.input(.space("　"))])
    }

    @Test mutating func holdingSpaceWithAnotherFingerStartsConversion() {
        _ = tracker.began(1, at: center("空白"), time: 0)
        #expect(tracker.began(2, at: center("か"), time: 0.2) == [])
        let tip = CGPoint(x: center("か").x, y: center("か").y - 40)
        tracker.moved(2, to: tip, time: 0.25)
        #expect(tracker.ended(2) == [start, kana("く")])
        // 押さえたままの2文字目以降は、普通の入力になる。
        #expect(tracker.began(3, at: center("た"), time: 0.4) == [])
        #expect(tracker.ended(3) == [kana("た")])
        #expect(tracker.ended(1) == [])
    }

    @Test mutating func releasingSpaceFirstStillStartsConversion() {
        _ = tracker.began(1, at: center("空白"), time: 0)
        _ = tracker.began(2, at: center("か"), time: 0.1)
        #expect(tracker.ended(1) == [])
        #expect(tracker.ended(2) == [start, kana("か")])
    }

    @Test mutating func slidingFromSpaceStartsConversion() {
        _ = tracker.began(1, at: center("空白"), time: 0)
        tracker.moved(1, to: center("は"), time: 0.05)
        #expect(tracker.ended(1) == [start, kana("は")])
    }

    @Test mutating func slidingToAKeyThatCannotStartAReadingDoesNothing() {
        _ = tracker.began(1, at: center("空白"), time: 0)
        tracker.moved(1, to: center("⌫"), time: 0.05)
        #expect(tracker.selection(for: 1) == nil)
        #expect(tracker.ended(1) == [])
    }

    /// 空白キーから滑らせる向きと同じ向きに、止まらずに払う。払った先は文字のキーではない。
    @Test(arguments: [("た", "ち"), ("あ", "い"), ("ま", "み"), ("わ", "を")])
    mutating func flickingOntoAFunctionKeyFlicksTheLastCharacter(key: String, expected: String) {
        let points = [center("空白"), center(key), CGPoint(x: center(key).x - 90, y: center(key).y)]
        _ = tracker.began(1, at: points[0], time: 0)
        var time = 0.0
        for (from, to) in zip(points, points.dropFirst()) {
            for step in 1...10 {
                let ratio = CGFloat(step) / 10
                time += 1 / 120
                tracker.moved(1, to: CGPoint(x: from.x + (to.x - from.x) * ratio, y: from.y + (to.y - from.y) * ratio), time: time)
            }
        }
        #expect(tracker.ended(1) == [start, kana(expected)])
    }

    @Test mutating func repeatedKeyIsNotTypedAgainWhenReleased() {
        let backspace = [KeyCommand.input(.backspace)]
        _ = tracker.began(1, at: center("⌫"), time: 0)
        #expect(tracker.repeated(1) == backspace)
        #expect(tracker.repeated(1) == backspace)
        // 離す前に次のキーを押しても、余分に消さない。
        #expect(tracker.began(2, at: center("か"), time: 1) == [])
        #expect(tracker.ended(1) == [])
        #expect(tracker.repeated(1) == [])
        #expect(tracker.ended(2) == [kana("か")])
        _ = tracker.began(3, at: center("⌫"), time: 2)
        #expect(tracker.ended(3) == backspace)
    }

    @Test mutating func overlappingTapsAreTypedInOrder() {
        _ = tracker.began(1, at: center("か"), time: 0)
        #expect(tracker.began(2, at: center("な"), time: 0.05) == [kana("か")])
        #expect(tracker.ended(1) == [])
        #expect(tracker.ended(2) == [kana("な")])
    }
}
