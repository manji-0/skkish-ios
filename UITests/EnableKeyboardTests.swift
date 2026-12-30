import XCTest

/// アプリの案内どおりに、設定アプリでSkkishキーボードを追加する。
@MainActor
final class EnableKeyboardTests: XCTestCase {
    private let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")

    func testAddKeyboardInSettings() {
        continueAfterFailure = false
        settings.launch()
        open("一般", "General")
        open("キーボード", "Keyboard")
        open("キーボード", "Keyboards")
        if row(["Skkish"]).waitForExistence(timeout: 3) { return }
        open("新しいキーボードを追加", "Add New Keyboard")
        open("Skkish")
        XCTAssertTrue(row(["新しいキーボードを追加", "Add New Keyboard"]).waitForExistence(timeout: 10), settings.debugDescription)
        XCTAssertTrue(row(["Skkish"]).waitForExistence(timeout: 5), settings.debugDescription)
    }

    private func row(_ labels: [String]) -> XCUIElement {
        let matches = NSCompoundPredicate(orPredicateWithSubpredicates: labels.map {
            NSPredicate(format: "label BEGINSWITH %@", $0)
        })
        return settings.cells.containing(matches).firstMatch
    }

    private func open(_ labels: String...) {
        let row = row(labels)
        _ = row.waitForExistence(timeout: 5)
        // iPadの設定アプリは、見えている行でも`isHittable`の判定に失敗することがあるので、枠の位置で調べて座標を押す。
        let screen = settings.windows.firstMatch.frame.insetBy(dx: 0, dy: 60)
        for _ in 0..<8 where !(row.exists && screen.contains(CGPoint(x: row.frame.midX, y: row.frame.midY))) {
            settings.swipeUp()
        }
        XCTAssertTrue(row.exists, "\(labels)\n\(settings.debugDescription)")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
}
