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

    private struct Press {
        let key: Int
        let start: CGPoint
        var direction: FlickDirection?
        /// 長押しで入力済みのキー。離しても、もう入力しない。
        var hasRepeated = false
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

    public mutating func moved(_ id: ID, to point: CGPoint) {
        guard let start = presses[id]?.start else { return }
        presses[id]?.direction = FlickDirection(from: start, to: point)
    }

    public mutating func ended(_ id: ID) -> KeyCommand? {
        defer { presses[id] = nil }
        return presses[id]?.hasRepeated == true ? nil : selection(for: id)?.option.command
    }

    /// 押し続けている間に繰り返す入力。
    public mutating func repeated(_ id: ID) -> KeyCommand? {
        presses[id]?.hasRepeated = true
        return selection(for: id)?.option.command
    }

    /// いま押されている指。
    public var ids: [ID] { Array(presses.keys) }

    public func selection(for id: ID) -> Selection? {
        guard let press = presses[id] else { return nil }
        let flick = press.direction.flatMap { keys[press.key].flicks[$0] }
        return Selection(key: press.key, option: flick ?? keys[press.key].tap, isFlick: flick != nil)
    }
}
