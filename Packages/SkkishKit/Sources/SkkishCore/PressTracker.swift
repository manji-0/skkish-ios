import CoreGraphics

extension FlickDirection {
    /// これより短い動きはフリックではなくタップとみなす。
    static let threshold: CGFloat = 18

    init?(from start: CGPoint, to end: CGPoint) {
        let dx = end.x - start.x, dy = end.y - start.y
        guard max(abs(dx), abs(dy)) >= Self.threshold else { return nil }
        if abs(dx) > abs(dy) {
            self = dx < 0 ? .left : .right
        } else {
            self = dy < 0 ? .up : .down
        }
    }
}

/// 指ごとの押下を追い、タップとフリックのどちらになるかを決める。
public struct PressTracker<ID: Hashable> {
    /// いま指を離したときに入力されるもの。
    public struct Selection: Equatable {
        /// `keys`の中での番号。
        public let key: Int
        public let option: KeyOption
        public let isFlick: Bool
    }

    /// 空白キーを左右に滑らせて、カーソルを動かしている状態。
    private struct Slide {
        /// 1文字を動かす距離。
        static var step: CGFloat { 10 }
        let origin: CGFloat
        var steps = 0
        var offset: Int

        init?(from start: CGPoint, to point: CGPoint) {
            switch FlickDirection(from: start, to: point) {
            case .left: offset = -1
            case .right: offset = 1
            case .up, .down, nil: return nil
            }
            // 滑らせ始めたと判定した時点で、ちょうど1文字動くようにする。
            origin = start.x + CGFloat(offset) * (FlickDirection.threshold - Self.step)
        }

        /// 前回から動いた文字数。
        mutating func move(to x: CGFloat) -> Int {
            let next = Int((x - origin) / Self.step)
            defer { steps = next }
            if next != steps { offset = (next - steps).signum() }
            return next - steps
        }
    }

    private struct Press {
        let key: Int
        let start: CGPoint
        var direction: FlickDirection?
        var slide: Slide?
        /// 長押しで入力済みのキー。離しても、もう入力しない。
        var hasRepeated = false
        /// 文字の上で止まったので、その文字から変換を始める。
        var isHeld = false
    }

    public let keys: [Key]
    public let frames: [CGRect]
    private var presses: [ID: Press] = [:]

    public init(keys: [Key], frames: [CGRect]) {
        self.keys = keys
        self.frames = frames
    }

    /// 前の指を離す前に次のキーを押しても押した順に入力するため、先に押されていたキーの入力を返す。
    public mutating func began(_ id: ID, at point: CGPoint) -> [KeyCommand] {
        let commands = ids.compactMap { ended($0) }
        if let key = frames.firstIndex(where: { $0.contains(point) }) { presses[id] = Press(key: key, start: point) }
        return commands
    }

    /// 指を離すのを待たずに入力するものを返す。
    public mutating func moved(_ id: ID, to point: CGPoint) -> [KeyCommand] {
        guard var press = presses[id] else { return [] }
        defer { presses[id] = press }
        let previous = option(of: press)
        press.direction = FlickDirection(from: press.start, to: point)
        // 変換を始めるのは、止まった文字でそのまま離したときだけにする。
        if option(of: press) != previous { press.isHeld = false }
        guard keys[press.key].role == .space else { return [] }
        if press.slide == nil { press.slide = Slide(from: press.start, to: point) }
        guard let moved = press.slide?.move(to: point.x) else { return [] }
        press.hasRepeated = true
        return Array(repeating: .input(.cursor(moved.signum())), count: abs(moved))
    }

    /// 滑らせてカーソルを動かしているなら、最後に動かした向き。左が-1、右が1。
    public func slideOffset(for id: ID) -> Int? { presses[id]?.slide?.offset }

    public mutating func ended(_ id: ID) -> KeyCommand? {
        defer { presses[id] = nil }
        return presses[id]?.hasRepeated == true ? nil : selection(for: id)?.option.command
    }

    /// 押し続けている間に繰り返す入力。
    public mutating func repeated(_ id: ID) -> KeyCommand? {
        presses[id]?.hasRepeated = true
        return selection(for: id)?.option.command
    }

    /// 指が文字の上で止まったときに呼ぶ。このあと別の文字に動かすと取り消される。
    public mutating func hold(_ id: ID) { presses[id]?.isHeld = true }

    /// いま押されている指。
    public var ids: [ID] { Array(presses.keys) }

    public func selection(for id: ID) -> Selection? {
        guard let press = presses[id] else { return nil }
        if let offset = press.slide?.offset {
            let option = KeyOption(offset < 0 ? "◀" : "▶", .input(.cursor(offset)))
            return Selection(key: press.key, option: option, isFlick: true)
        }
        let option = option(of: press)
        return Selection(
            key: press.key, option: press.isHeld ? option.held ?? option : option, isFlick: option != keys[press.key].tap
        )
    }

    private func option(of press: Press) -> KeyOption {
        press.direction.flatMap { keys[press.key].flicks[$0] } ?? keys[press.key].tap
    }
}
