import CoreGraphics
import Foundation

/// 指ごとの押下を追い、タップ・フリック・SandSのどれになるかを決める。
public struct PressTracker<ID: Hashable> {
    /// いま指を離したときに入力されるもの。
    public struct Selection: Equatable {
        /// `keys`の中での番号。
        public let key: Int
        public let option: KeyOption
        public let isFlick: Bool
        public let startsConversion: Bool

        public var commands: [KeyCommand] {
            startsConversion ? [.input(.startConversion), option.command] : [option.command]
        }
    }

    private struct Press {
        let key: Int
        let start: CGPoint
        var direction: FlickDirection?
        var slide: SlideGesture?
        /// 空白キーを押さえている間に、別の指で打たれたキー。
        let isChorded: Bool
        /// 別の指のキーのために使われた空白キー。離しても何も入力しない。
        var isConsumed = false
        /// 長押しで入力済みのキー。離しても、もう入力しない。
        var hasRepeated = false
    }

    public let keys: [Key]
    public let frames: [CGRect]
    private let form: KeyLayout.Form
    private var presses: [ID: Press] = [:]

    public init(keys: [Key], frames: [CGRect], form: KeyLayout.Form) {
        self.keys = keys
        self.frames = frames
        self.form = form
    }

    /// 前の指を離す前に次のキーを押しても押した順に入力するため、先に押されていたキーの入力を返す。
    public mutating func began(_ id: ID, at point: CGPoint, time: TimeInterval) -> [KeyCommand] {
        var commands: [KeyCommand] = []
        var isChorded = false
        for (other, press) in presses where !press.isConsumed {
            // 空白キーだけは、SandSのShiftのように押さえたままにできる。
            if let slide = press.slide, !slide.isSliding {
                presses[other]?.isConsumed = true
                isChorded = true
            } else {
                commands += ended(other)
            }
        }
        if let key = frames.firstIndex(where: { $0.contains(point) }) {
            let slide = keys[key].startsConversion ? SlideGesture(
                frames: frames, origin: key, targets: Set(keys.indices.filter { keys[$0].tap.canStartReading }),
                allowsFlick: form == .flick, at: point, time: time
            ) : nil
            presses[id] = Press(key: key, start: point, slide: slide, isChorded: isChorded)
        }
        return commands
    }

    public mutating func moved(_ id: ID, to point: CGPoint, time: TimeInterval) {
        guard var press = presses[id], !press.isConsumed else { return }
        if press.slide != nil {
            press.slide?.move(to: point, time: time)
        } else {
            press.direction = FlickDirection(from: press.start, to: point)
        }
        presses[id] = press
    }

    public mutating func ended(_ id: ID) -> [KeyCommand] {
        defer { presses[id] = nil }
        return presses[id]?.hasRepeated == true ? [] : selection(for: id)?.commands ?? []
    }

    /// 押し続けている間に繰り返す入力。
    public mutating func repeated(_ id: ID) -> [KeyCommand] {
        presses[id]?.hasRepeated = true
        return selection(for: id)?.commands ?? []
    }

    /// いま押されている指。
    public var ids: [ID] { Array(presses.keys) }

    /// 滑らせた先が読みを始められないキーなら`nil`。
    public func selection(for id: ID) -> Selection? {
        guard let press = presses[id], !press.isConsumed else { return nil }
        if let slide = press.slide, slide.isSliding {
            guard let target = slide.target else { return nil }
            let selection = selection(key: target.key, direction: target.direction, startsConversion: true)
            return selection.startsConversion ? selection : nil
        }
        return selection(key: press.key, direction: press.direction, startsConversion: press.isChorded)
    }

    private func selection(key: Int, direction: FlickDirection?, startsConversion: Bool) -> Selection {
        let flick = direction.flatMap { keys[key].flicks[$0] }
        let option = flick ?? keys[key].tap
        return Selection(
            key: key, option: option, isFlick: flick != nil,
            startsConversion: startsConversion && option.canStartReading
        )
    }
}
