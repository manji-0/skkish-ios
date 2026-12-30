import CoreGraphics
import Foundation
import Testing
@testable import SkkishCore

/// 幅80・高さ54のキーが並ぶ5列4行のフリック面で、空白キー（4列目・1行目）から滑らせる。
@Suite struct SlideGestureTests {
    private static let size = CGSize(width: 80, height: 54)
    private static let frames = (0..<20).map {
        CGRect(x: CGFloat($0 % 5) * size.width, y: CGFloat($0 / 5) * size.height, width: size.width, height: size.height)
    }
    private static let space = 9, a = 1, ka = 2, sa = 3, ta = 6, na = 7, ha = 8, ra = 13, wa = 17

    private static let characters: Set = [1, 2, 3, 6, 7, 8, 11, 12, 13, 17]

    private static func center(_ key: Int) -> CGPoint { CGPoint(x: frames[key].midX, y: frames[key].midY) }

    /// 60Hzで通知される指の動き。
    private struct Finger {
        var gesture = SlideGesture(frames: frames, origin: space, targets: characters, at: center(space), time: 0)
        var point = center(space)
        var time = 0.0

        /// - Parameter speed: 1秒あたりの移動量（ポイント）。
        mutating func move(to end: CGPoint, speed: Double) {
            let start = point
            let steps = max(1, Int(hypot(end.x - start.x, end.y - start.y) / speed * 60))
            for step in 1...steps {
                let ratio = CGFloat(step) / CGFloat(steps)
                time += 1 / 60
                point = CGPoint(x: start.x + (end.x - start.x) * ratio, y: start.y + (end.y - start.y) * ratio)
                gesture.move(to: point, time: time)
            }
        }
        mutating func move(by offset: CGVector, speed: Double) {
            move(to: CGPoint(x: point.x + offset.dx, y: point.y + offset.dy), speed: speed)
        }
        mutating func pause(_ duration: Double) { time += duration }
    }

    @Test func stayingOnTheKeyIsATap() {
        var finger = Finger()
        finger.move(by: CGVector(dx: -20, dy: 10), speed: 300)
        #expect(!finger.gesture.isSliding)
        #expect(finger.gesture.target == nil)
    }

    @Test(arguments: [a, ka, na, ha])
    func slidingAndLiftingTypesTheTapCharacter(key: Int) {
        var finger = Finger()
        finger.move(to: Self.center(key), speed: 900)
        #expect(finger.gesture.target == .init(key: key, direction: nil))
        finger.pause(0.5)
        finger.move(by: CGVector(dx: 2, dy: 1), speed: 100)
        #expect(finger.gesture.target == .init(key: key, direction: nil))
    }

    @Test(arguments: [
        (CGVector(dx: -45, dy: 0), FlickDirection.left), (CGVector(dx: 0, dy: -45), .up),
        (CGVector(dx: 45, dy: 0), .right), (CGVector(dx: 0, dy: 45), .down),
    ])
    func flickingAfterReachingTheKey(offset: CGVector, direction: FlickDirection) {
        var finger = Finger()
        finger.move(to: Self.center(Self.ka), speed: 900)
        finger.pause(0.08)
        finger.move(by: offset, speed: 600)
        #expect(finger.gesture.target == .init(key: Self.ka, direction: direction))
        // フリックした先で少し止まってから離しても変わらない。
        finger.pause(0.3)
        finger.move(by: CGVector(dx: 1, dy: 1), speed: 100)
        #expect(finger.gesture.target == .init(key: Self.ka, direction: direction))
    }

    /// 目的のキーで止まらずに払っても、払った先のキーではなくフリックになる。
    @Test(arguments: [
        (ha, CGVector(dx: 0, dy: 54), FlickDirection.down), (na, CGVector(dx: 0, dy: 54), .down),
        (ka, CGVector(dx: 0, dy: 60), .down), (sa, CGVector(dx: 0, dy: 60), .down), (ra, CGVector(dx: 0, dy: 50), .down),
        (na, CGVector(dx: 0, dy: -54), .up), (ha, CGVector(dx: 10, dy: 50), .down), (ka, CGVector(dx: 70, dy: 5), .right),
    ])
    func flickingWithoutPausing(key: Int, offset: CGVector, direction: FlickDirection) {
        var finger = Finger()
        finger.move(to: Self.center(key), speed: 900)
        finger.move(by: offset, speed: 900)
        #expect(finger.gesture.target == .init(key: key, direction: direction))
    }

    /// 親指の弧に沿って滑らせても、曲がり角とはみなさない。
    @Test(arguments: [a, ka, na, ta, ra, wa], [20.0, -20.0])
    func curvedSlidesTypeTheKeyUnderTheFinger(key: Int, bulge: Double) {
        var finger = Finger()
        let start = finger.point, end = Self.center(key)
        let length = hypot(end.x - start.x, end.y - start.y)
        let normal = CGVector(dx: -(end.y - start.y) / length, dy: (end.x - start.x) / length)
        for step in 1...12 {
            let ratio = Double(step) / 12
            let height = 4 * bulge * ratio * (1 - ratio)
            finger.move(to: CGPoint(
                x: start.x + (end.x - start.x) * ratio + normal.dx * height,
                y: start.y + (end.y - start.y) * ratio + normal.dy * height
            ), speed: 900)
        }
        #expect(finger.gesture.target == .init(key: key, direction: nil))
    }

    @Test func flickingOutOfTheKeyboardStillCounts() {
        var finger = Finger()
        finger.move(to: Self.center(Self.wa), speed: 900)
        finger.move(by: CGVector(dx: 0, dy: 60), speed: 900)
        #expect(finger.gesture.target == .init(key: Self.wa, direction: .down))
    }

    /// 目的のキーで一瞬だけ緩めて、滑らせてきた向きのまま払う。止まったとみなす時間には届かない。
    @Test(arguments: [
        (ta, CGVector(dx: -36, dy: 0)), (na, CGVector(dx: -60, dy: 0)), (ha, CGVector(dx: -60, dy: 0)),
        (ka, CGVector(dx: -60, dy: 0)),
    ])
    func slowingDownBrieflyStartsAFlickInTheSameDirection(key: Int, offset: CGVector) {
        var finger = Finger()
        finger.move(to: Self.center(key), speed: 1200)
        finger.move(by: CGVector(dx: -4, dy: 0), speed: 120)
        finger.move(by: offset, speed: 900)
        #expect(finger.gesture.target == .init(key: key, direction: .left))
    }

    /// 手前で減速してから、ゆっくり目的のキーまで寄せるのはフリックではない。
    @Test func creepingToTheTargetIsNotAFlick() {
        var finger = Finger()
        finger.move(to: CGPoint(x: Self.center(Self.na).x - 20, y: Self.center(Self.na).y), speed: 1200)
        finger.move(to: Self.center(Self.ta), speed: 220)
        #expect(finger.gesture.target == .init(key: Self.ta, direction: nil))
        // 寄せた所から払えば、そこからのフリックになる。
        finger.move(by: CGVector(dx: -36, dy: 0), speed: 900)
        #expect(finger.gesture.target == .init(key: Self.ta, direction: .left))
    }

    @Test func pausingOnTheWayDoesNotFixTheTarget() {
        var finger = Finger()
        finger.move(to: Self.center(Self.ha), speed: 900)
        finger.pause(0.2)
        finger.move(to: Self.center(Self.a), speed: 900)
        #expect(finger.gesture.target == .init(key: Self.a, direction: nil))
    }

    /// iPhoneの大西配列と同じ小さいキー。途中で止まってから隣のキーへ移っても、離した位置のキーになる。
    @Test(arguments: [40.0, 54.0])
    func smallKeysTakeTheKeyUnderTheFinger(height: Double) {
        let frames = (0..<40).map { CGRect(x: Double($0 % 10) * 39, y: Double($0 / 10) * height, width: 39, height: height) }
        func center(_ key: Int) -> CGPoint { CGPoint(x: frames[key].midX, y: frames[key].midY) }
        for (rest, target) in [(13, 12), (13, 3), (13, 14)] {
            var gesture = SlideGesture(frames: frames, origin: 34, targets: Set(0..<30), allowsFlick: false, at: center(34), time: 0)
            gesture.move(to: center(rest), time: 0.1)
            gesture.move(to: center(rest), time: 0.4)
            gesture.move(to: center(target), time: 0.45)
            #expect(gesture.target == .init(key: target, direction: nil))
        }
    }

    @Test func returningToTheOriginCancels() {
        var finger = Finger()
        finger.move(to: Self.center(Self.na), speed: 900)
        finger.move(to: Self.center(Self.space), speed: 900)
        #expect(finger.gesture.isSliding)
        #expect(finger.gesture.target == nil)
    }
}
