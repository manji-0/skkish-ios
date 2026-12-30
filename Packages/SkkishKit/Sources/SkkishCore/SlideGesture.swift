import CoreGraphics
import Foundation

extension FlickDirection {
    /// これより短い動きはフリックではなくタップとみなす。
    public static let threshold: CGFloat = 18

    public init?(from start: CGPoint, to end: CGPoint) {
        let dx = end.x - start.x, dy = end.y - start.y
        guard max(abs(dx), abs(dy)) >= Self.threshold else { return nil }
        if abs(dx) > abs(dy) {
            self = dx < 0 ? .left : .right
        } else {
            self = dy < 0 ? .up : .down
        }
    }
}

/// あるキーを押した指を離さずに別のキーまで滑らせ、そこからフリックする操作。
///
/// 目的のキーへの移動とフリックは1本の軌跡につながるため、指の動きが緩んだ所を
/// 目的のキーとみなし、そこからの動きをフリックとして読む。
public struct SlideGesture: Sendable {
    public struct Target: Equatable, Sendable {
        /// `frames`の中での番号。
        public let key: Int
        public let direction: FlickDirection?
    }

    /// この半径の中にこの時間とどまったら、動きが緩んだとみなす。
    private static let restRadius: CGFloat = 10
    private static let restDuration: TimeInterval = 0.06
    /// フリックとみなす最大の距離。これを超えたら、まだ別のキーへ移動している途中とみなす。
    private static let minimumFlickLimit: CGFloat = 50
    private static let flickLimitRatio: CGFloat = 0.85

    private let frames: [CGRect]
    private let origin: Int
    private let allowsFlick: Bool
    private var hasLeftOrigin = false
    private var position: CGPoint
    private var rest: (point: CGPoint, time: TimeInterval)
    private var anchor: (key: Int, point: CGPoint)?

    /// - Parameter allowsFlick: 目的のキーからのフリックを読むかどうか。小さいキーが並ぶ配列では、
    ///   フリックと隣のキーへの移動を距離で区別できないので、離した位置のキーだけを見る。
    public init(frames: [CGRect], origin: Int, allowsFlick: Bool = true, at point: CGPoint, time: TimeInterval) {
        self.frames = frames
        self.origin = origin
        self.allowsFlick = allowsFlick
        position = point
        rest = (point, time)
    }

    /// 元のキーから一度も出ていなければ`false`。このときは普通のタップとして扱う。
    public var isSliding: Bool { hasLeftOrigin }

    /// いま指を離したときに入力されるキー。元のキーに戻っていれば`nil`。
    public var target: Target? {
        guard hasLeftOrigin else { return nil }
        if let anchor {
            return Target(key: anchor.key, direction: FlickDirection(from: anchor.point, to: position))
        }
        guard let key = key(at: position), key != origin else { return nil }
        return Target(key: key, direction: nil)
    }

    public mutating func move(to point: CGPoint, time: TimeInterval) {
        // 指が止まっている間は通知が来ないので、次に動いたときに、それまで止まっていたかを調べる。
        settleIfResting(until: time)
        position = point
        if key(at: point) != origin { hasLeftOrigin = true }
        if hypot(point.x - rest.point.x, point.y - rest.point.y) > Self.restRadius { rest = (point, time) }
        if let anchor {
            let size = frames[anchor.key].size
            let limit = CGSize(
                width: max(Self.minimumFlickLimit, size.width * Self.flickLimitRatio),
                height: max(Self.minimumFlickLimit, size.height * Self.flickLimitRatio)
            )
            if abs(point.x - anchor.point.x) > limit.width || abs(point.y - anchor.point.y) > limit.height {
                self.anchor = nil
            }
        }
    }

    private mutating func settleIfResting(until time: TimeInterval) {
        guard allowsFlick, hasLeftOrigin, anchor == nil, time - rest.time >= Self.restDuration,
              let key = key(at: rest.point), key != origin else { return }
        anchor = (key, rest.point)
    }

    private func key(at point: CGPoint) -> Int? { frames.firstIndex { $0.contains(point) } }
}
