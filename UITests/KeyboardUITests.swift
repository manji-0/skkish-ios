import XCTest

/// 実際のキーボード拡張を、設定アプリの入力欄で操作する。
/// 事前に`EnableKeyboardTests`でSkkishキーボードを有効にしておく。
@MainActor
final class KeyboardUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launch()
        let download = app.buttons["辞書をダウンロード"]
        if download.waitForExistence(timeout: 5) {
            download.tap()
            XCTAssertTrue(app.buttons["辞書を更新"].waitForExistence(timeout: 90))
        }
    }

    private var field: XCUIElement { app.descendants(matching: .any)["tryout"].firstMatch }
    private var text: String { field.value as? String ?? "" }

    private func choose(_ options: String...) {
        for option in options {
            let row = app.buttons[option].firstMatch
            for _ in 0..<4 where !(row.exists && row.isHittable) { app.swipeUp() }
            row.tap()
        }
        app.swipeDown()
        app.swipeDown()
        field.tap()
        switchToSkkish()
    }

    /// 初めて使うときはシステムのキーボードが出るので、地球儀キーの長押しで選ぶ。
    private func switchToSkkish() {
        if key("⌫").waitForExistence(timeout: 3) { return }
        func button(_ labels: String...) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
        }
        let introduction = button("Continue", "続ける")
        if introduction.exists { introduction.tap() }
        let globe = button("Next keyboard", "次のキーボード")
        if UIDevice.current.userInterfaceIdiom == .pad {
            // iPadの一覧は、指を離さずに項目まで滑らせて選ぶ。最後に追加したSkkishは一番下にある。
            let start = globe.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(
                forDuration: 1.2, thenDragTo: start.withOffset(CGVector(dx: 60, dy: -68)),
                withVelocity: 150, thenHoldForDuration: 0.5
            )
        } else {
            globe.press(forDuration: 1.2)
            let choice = app.tables.cells.containing(NSPredicate(format: "label BEGINSWITH 'Skkish'")).firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 5), app.debugDescription)
            choice.tap()
        }
        XCTAssertTrue(key("⌫").waitForExistence(timeout: 15), app.debugDescription)
    }

    private func key(_ label: String) -> XCUIElement { app.descendants(matching: .any)["key-\(label)"].firstMatch }
    private func candidate(_ text: String) -> XCUIElement { app.descendants(matching: .any)["candidate-\(text)"].firstMatch }
    private func tap(_ labels: String...) { labels.forEach { key($0).tap() } }

    private func flick(_ label: String, dx: CGFloat = 0, dy: CGFloat = 0) {
        let start = key(label).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.02, thenDragTo: start.withOffset(CGVector(dx: dx * 45, dy: dy * 45)))
    }

    private func expectText(_ expected: String, line: UInt = #line) {
        let matches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: field)
        _ = XCTWaiter.wait(for: [matches], timeout: 5)
        XCTAssertEqual(text, expected, line: line)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 文書から得られる文脈は途中で切れることがある。それを未確定文字列が失われたとみなさないこと。
    func testCompositionSurvivesPunctuationAndPauses() {
        choose("通常フリック", "入力した文字すべて", "大西配列キーボード", "ダイアラ")
        for _ in 0..<3 {
            tap("か", "な", "、")
            flick("、", dx: -1)
        }
        tap("た")
        Thread.sleep(forTimeInterval: 1.5)
        tap("な")
        Thread.sleep(forTimeInterval: 1.5)
        let anyCandidate = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'candidate-'")).firstMatch
        XCTAssertTrue(anyCandidate.exists)
        // 見えているとおりに確定し、句読点も失わない。
        let shown = text
        XCTAssertEqual(shown.filter { "、。".contains($0) }, "、。、。、。")
        tap("改行")
        XCTAssertFalse(anyCandidate.exists)
        expectText(shown)
    }

    func testSKKModeConvertsOnlyAfterStartKey() {
        choose("通常フリック", "変換開始から入力した文字だけ", "大西配列キーボード", "ダイアラ")
        tap("か", "な")
        expectText("かな")
        XCTAssertFalse(candidate("かな").exists)

        tap("小゛゜")
        tap("は", "小゛゜")
        expectText("かなば")

        // 押し間違えたら、もう一度押して取り消せる。
        tap("▽変換")
        capture("skk-start")
        tap("▽変換", "ま")
        expectText("かなばま")
        tap("⌫")

        tap("▽変換", "か")
        flick("わ", dy: -1)
        flick("さ", dx: -1)
        tap("小゛゜")
        XCTAssertTrue(candidate("漢字").waitForExistence(timeout: 10))
        capture("skk-composing")
        candidate("漢字").tap()
        expectText("かなば漢字")

        tap("や")
        expectText("かなば漢字や")
        tap("◀", "◀", "あ", "▶", "ま")
        expectText("かなば漢あ字まや")
        tap("⌫", "◀", "⌫", "▶", "▶", "⌫", "⌫")
        expectText("かなば漢")

        tap("▽変換", "か")
        tap("▽変換", "わ")
        XCTAssertTrue(candidate("変わ").waitForExistence(timeout: 10))
        capture("skk-okuri")
        // 送り仮名を打つと、先頭の候補が選ばれている。
        tap("改行")
        expectText("かなば漢変わ")

        tap("空白")
        expectText("かなば漢変わ　")

        tap("▽変換")
        flick("た", dx: -1)
        tap("か")
        XCTAssertTrue(candidate("地下").waitForExistence(timeout: 10))
        expectText("かなば漢変わ　地下")
        capture("skk-preview")
        tap("改行")
        expectText("かなば漢変わ　地下")
        tap("⌫", "⌫")

        // SKK-JISYO.Lにはなく、同梱した用語の辞書だけにある語。
        tap("▽変換", "や")
        tap("さ", "小゛゜")
        XCTAssertTrue(candidate("や座").waitForExistence(timeout: 10))
        candidate("や座").tap()
        expectText("かなば漢変わ　や座")
        tap("⌫", "⌫")

        // 変換中に数字モードへ移ると、見えている候補で確定し、数字は常にそのまま入る。
        tap("▽変換", "か")
        flick("ABC", dy: -1)
        tap("5", "#", "空白")
        XCTAssertGreaterThan(key("4").frame.minY, key("1").frame.minY)
        capture("dialer")
        expectText("かなば漢変わ　蚊5# ")
        XCTAssertFalse(candidate("か5").exists)
    }

    /// アプリの外の、WebViewの入力欄でも未確定文字列が保たれることを確かめる。
    func testCompositionSurvivesInSafari() throws {
        choose("通常フリック", "変換開始から入力した文字だけ")
        let page = try XCTUnwrap(ProcessInfo.processInfo.environment["SKKISH_TEST_PAGE"].flatMap(URL.init(string:)))
        app = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        app.open(page)
        let memo = app.webViews.textViews["memo"].firstMatch
        XCTAssertTrue(memo.waitForExistence(timeout: 30), app.debugDescription)
        memo.tap()
        switchToSkkish()
        tap("▽変換", "か")
        flick("わ", dy: -1)
        flick("さ", dx: -1)
        tap("小゛゜")
        XCTAssertTrue(candidate("漢字").waitForExistence(timeout: 10))
        // 未確定文字列が失われたと誤って判断すると、この間に候補が消える。
        Thread.sleep(forTimeInterval: 1.5)
        capture("safari")
        XCTAssertTrue(candidate("漢字").exists)
        candidate("漢字").tap()
        tap("や")
        let matches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '漢字や'"), object: memo)
        _ = XCTWaiter.wait(for: [matches], timeout: 5)
        XCTAssertEqual(memo.value as? String, "漢字や")
    }

    /// 開いた入力欄の種類に合うモードで始まる。
    /// Safariは同じページの中で欄を移ったことをキーボードに知らせないので、欄ごとにページを開き直す。
    func testModeFollowsTheFieldType() throws {
        choose("通常フリック", "変換開始から入力した文字だけ", "大西配列キーボード", "ダイアラ")
        let page = try XCTUnwrap(ProcessInfo.processInfo.environment["SKKISH_TEST_PAGE"].flatMap(URL.init(string:)))
        app = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        for (name, expected) in [("memo", "か"), ("email", "h"), ("amount", "5"), ("url", "h"), ("memo", "か")] {
            app.open(page)
            let input = app.webViews.descendants(matching: .any)[name].firstMatch
            XCTAssertTrue(input.waitForExistence(timeout: 30), app.debugDescription)
            input.tap()
            switchToSkkish()
            XCTAssertTrue(key(expected).waitForExistence(timeout: 5), name)
            capture("field-\(name)")
        }
    }

    func testPicksACandidateFromTheList() {
        choose("通常フリック", "変換開始から入力した文字だけ")
        let toggle = app.descendants(matching: .any)["toggle-candidate-list"].firstMatch
        tap("▽変換")
        flick("か", dy: 1)
        flick("あ", dy: -1)
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        toggle.tap()
        let list = app.descendants(matching: .any)["candidate-list"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        XCTAssertFalse(key("か").exists)
        capture("candidate-list")
        // 閉じると、読みを保ったままキーに戻る。
        toggle.tap()
        XCTAssertTrue(key("か").waitForExistence(timeout: 5))
        toggle.tap()
        let last = candidate("コウ")
        for _ in 0..<20 where !(last.exists && last.isHittable) { list.swipeUp() }
        capture("candidate-list-end")
        last.tap()
        XCTAssertTrue(key("か").waitForExistence(timeout: 5))
        tap("か")
        expectText("コウか")
    }

    func testUndoesACommit() {
        choose("通常フリック", "変換開始から入力した文字だけ")
        tap("▽変換")
        flick("あ", dy: 1)
        flick("か", dy: -1)
        tap("▽変換")
        flick("ら", dx: -1)
        XCTAssertTrue(candidate("送り").waitForExistence(timeout: 10))
        candidate("送り").tap()
        tap("ま")
        expectText("送りま")
        let undo = app.descendants(matching: .any)["undo-commit"].firstMatch
        // 文書から文脈が届いたあとも、取り消せること。
        Thread.sleep(forTimeInterval: 1.5)
        capture("undo")
        undo.tap()
        XCTAssertTrue(candidate("贈り").waitForExistence(timeout: 5))
        capture("undone")
        candidate("贈り").tap()
        expectText("贈りま")
        undo.tap()
        candidate("送り").tap()
        expectText("送りま")
        // カーソルを動かすと、取り消しの対象がなくなる。
        XCTAssertTrue(undo.exists)
        tap("◀")
        XCTAssertTrue(undo.waitForNonExistence(timeout: 5))

        // 離すまで消し続ける。
        tap("▶")
        for _ in 0..<12 { tap("な") }
        key("⌫").press(forDuration: 2.5)
        expectText("")
    }

    func testSlidingTheSpaceKeyMovesTheCursor() {
        choose("通常フリック", "変換開始から入力した文字だけ", "大西配列キーボード")
        func slide(_ dx: CGFloat, hold: TimeInterval = 0) {
            let start = key("空白").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(
                forDuration: 0.02, thenDragTo: start.withOffset(CGVector(dx: dx, dy: 0)),
                withVelocity: .default, thenHoldForDuration: hold
            )
        }
        tap("か", "な", "た", "さ")
        slide(-43)
        tap("あ")
        expectText("かあなたさ")
        // 右端で止めている間は、末尾まで動き続ける。
        slide(key("空白").frame.width / 2 - 5, hold: 1.5)
        tap("や")
        expectText("かあなたさや")
        tap("ABC")
        slide(-43)
        tap("h", "空白")
        expectText("かあなh たさや")
    }

    func testKatakanaMode() {
        choose("通常フリック", "変換開始から入力した文字だけ")
        flick("ABC", dy: 1)
        tap("カ", "小゛゜", "タ")
        capture("katakana")
        // 変換は、カナモードでも同じように使える。
        tap("▽変換", "カ")
        flick("ワ", dy: -1)
        flick("サ", dx: -1)
        tap("小゛゜")
        XCTAssertTrue(candidate("漢字").waitForExistence(timeout: 10))
        candidate("漢字").tap()
        flick("ABC", dy: 1)
        tap("か")
        // 読みの入力中にフリックすると、読みをカタカナで確定する。
        tap("▽変換", "な")
        tap("た")
        flick("ABC", dy: 1)
        tap("か", "ABC", "あいう", "か")
        expectText("ガタ漢字かナタかか")
    }

    func testStandardModeConvertsEverything() {
        choose("通常フリック", "入力した文字すべて")
        tap("わ", "た")
        flick("さ", dx: -1)
        XCTAssertTrue(candidate("私").waitForExistence(timeout: 10))
        capture("standard-composing")
        // 前の実行で学習した語が先頭に来ることがあるので、候補を直接選ぶ。
        candidate("私").tap()
        expectText("私")
        tap("カナ", "ワ")
        expectText("私ワ")
        // 候補を選んだまま次を打つと、選んだ語だけが確定し、次の読みは未確定のまま続く。
        tap("かな", "わ", "た")
        flick("さ", dx: -1)
        tap("空白")
        let selected = text
        tap("な")
        flick("な", dy: 1)
        let shown = text
        XCTAssertTrue(shown.hasPrefix(selected) && shown.count <= selected.count + 2, shown)
        tap("改行")
        expectText(shown)
    }

    func testOnishiAlphabetIsDefaultAndTypes() {
        choose("大西配列キーボード")
        tap("ABC")
        flick("h", dy: -1)
        tap("e", "l", "l", "o", "空白", "w", "-")
        capture("onishi")
        expectText("Hello w-")
        flick("q", dy: 1)
        flick("h", dy: 1)
        flick("c", dx: -1)
        flick("k", dy: -1)
        expectText("Hello w-1@{K")
    }

    func testKonishiAlphabetFlicks() {
        choose("小西配列フリック")
        tap("ABC")
        flick("t", dy: -1)
        flick("o", dx: 1)
        tap("e")
        flick("t", dx: 1)
        capture("konishi")
        expectText("the key")
    }

    func testOnishiRomajiConvertsBySelectingCandidate() {
        choose("大西配列キーボード（ローマ字入力）", "変換開始から入力した文字だけ")
        tap("k", "a")
        expectText("か")
        tap("▽変換", "h")
        tap("o", "n")
        XCTAssertTrue(candidate("本").waitForExistence(timeout: 10))
        capture("onishi-romaji")
        candidate("本").tap()
        tap("d", "e", "s", "u", "。")
        expectText("か本です。")

        // 文字の上フリックで、その文字から変換と送り仮名が始まる。
        flick("k", dy: -1)
        tap("a")
        flick("w", dy: -1)
        tap("a")
        XCTAssertTrue(candidate("変わ").waitForExistence(timeout: 10))
        capture("onishi-okuri")
        candidate("変わ").tap()
        expectText("か本です。変わ")
    }

    func testQwertyTypesRomajiAndAlphabet() {
        choose("QWERTY配列キーボード（ローマ字入力）", "変換開始から入力した文字だけ", "QWERTY配列キーボード")
        flick("h", dy: -1)
        tap("o", "n")
        XCTAssertTrue(candidate("本").waitForExistence(timeout: 10))
        capture("qwerty-romaji")
        candidate("本").tap()
        tap("d", "a", "ー", "。", "ABC")
        flick("q", dy: -1)
        tap("w", "-", ".")
        flick("p", dy: 1)
        capture("qwerty")
        expectText("本だー。Qw-.0")
    }

    func testRegistersAWordInPlace() {
        choose("通常フリック", "変換開始から入力した文字だけ", "大西配列キーボード", "ダイアラ")
        tap("▽変換", "な")
        tap("ら", "ま")
        app.descendants(matching: .any)["register-word"].firstMatch.tap()
        tap("▽変換", "か")
        flick("わ", dy: -1)
        flick("さ", dx: -1)
        tap("小゛゜")
        XCTAssertTrue(candidate("漢字").waitForExistence(timeout: 10))
        candidate("漢字").tap()
        // 句読点を含む未確定文字列も、文書から失われたと誤って判断しない。
        tap("、")
        Thread.sleep(forTimeInterval: 1)
        tap("⌫", "ABC", "x", "123", "7")
        capture("register")
        tap("改行")
        expectText("漢字x7")

        tap("あいう")
        tap("▽変換", "な")
        tap("ら", "ま")
        XCTAssertTrue(candidate("漢字x7").waitForExistence(timeout: 10))
        capture("registered")
        candidate("漢字x7").tap()
        expectText("漢字x7漢字x7")

        app.descendants(matching: .any)["open-word-list"].firstMatch.tap()
        let row = app.descendants(matching: .any)["word-漢字x7"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        capture("word-list")
        // 行の左端の削除の印を押してから、右端に出る「削除」を押す。
        row.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 24, dy: 0)).tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == '削除'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
        capture("word-delete")
        confirm.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
        app.descendants(matching: .any)["close-word-list"].firstMatch.tap()
        tap("▽変換", "な")
        tap("ら", "ま")
        XCTAssertTrue(candidate("慣らま").waitForExistence(timeout: 5))
        XCTAssertFalse(candidate("漢字x7").exists)
    }

    func testNumberKeyboard() {
        choose("専用キーボード")
        flick("ABC", dy: -1)
        tap("1", "2", ":", "3", "0")
        flick("(", dy: 1)
        capture("number-keyboard")
        expectText("12:30[")
    }

    private func openTutorial() {
        app.swipeDown()
        app.buttons["使い方の練習"].firstMatch.tap()
        app.buttons["練習を始める"].tap()
        XCTAssertTrue(app.textFields["tutorial-field"].waitForExistence(timeout: 5))
        switchToSkkish()
    }

    /// 「できました」が出ることを確かめて、次の課題に進む。
    private func finishLesson(_ name: String, line: UInt = #line) {
        let correct = app.descendants(matching: .any)["tutorial-correct"].firstMatch
        XCTAssertTrue(correct.waitForExistence(timeout: 5), "\(name): \(app.textFields["tutorial-field"].value ?? "")", line: line)
        capture("tutorial-\(name)")
        app.buttons["tutorial-next"].tap()
        XCTAssertTrue(correct.waitForNonExistence(timeout: 5), line: line)
    }

    private func select(_ text: String) {
        XCTAssertTrue(candidate(text).waitForExistence(timeout: 10))
        for _ in 0..<10 where !candidate(text).isSelected { tap("空白") }
    }

    /// シミュレータには物理キーボードがつながっているので、一度しまうと、次からキーボードが出なくなる。
    /// 名前順で最後に実行し、設定は`Scripts/uitest.sh`が次の実行の前に戻す。
    func testZDismissKeyCommitsAndHidesTheKeyboard() {
        choose("通常フリック", "変換開始から入力した文字だけ")
        // 単語登録の途中でも、入力欄に「【】」を残さない。
        tap("な", "▽変換", "ら", "ま")
        app.descendants(matching: .any)["register-word"].firstMatch.tap()
        tap("た")
        capture("dismiss-key")
        tap("閉じる")
        XCTAssertTrue(key("⌫").waitForNonExistence(timeout: 5))
        expectText("ならま")
    }

    func testHoldingALetterStartsConversion() {
        choose("通常フリック", "変換開始から入力した文字だけ")
        func hold(_ label: String, dx: CGFloat = 0, dy: CGFloat = 0) {
            let start = key(label).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(
                forDuration: 0.02, thenDragTo: start.withOffset(CGVector(dx: dx * 45, dy: dy * 45)),
                withVelocity: .fast, thenHoldForDuration: 0.6
            )
        }
        // 同じ文字を続けて打っても、変換は始まらない。
        tap("か", "か")
        expectText("かか")
        XCTAssertFalse(candidate("か").exists)
        key("か").press(forDuration: 0.6)
        flick("わ", dy: -1)
        flick("さ", dx: -1)
        tap("小゛゜")
        XCTAssertTrue(candidate("漢字").waitForExistence(timeout: 10))
        // 確定の操作をしなくても、次の語を始めると「漢字」が確定する。
        hold("あ", dy: 1)
        flick("か", dy: -1)
        hold("ら", dx: -1)
        XCTAssertTrue(candidate("送り").waitForExistence(timeout: 10))
        capture("hold-okuri")
        candidate("送り").tap()
        expectText("かか漢字送り")
        // 送り仮名の付かない語なら、▽を押した時点で確定し、候補が消える。
        tap("▽変換", "か")
        flick("わ", dy: -1)
        flick("さ", dx: -1)
        tap("小゛゜")
        XCTAssertTrue(candidate("漢字").waitForExistence(timeout: 10))
        tap("▽変換")
        XCTAssertTrue(candidate("漢字").waitForNonExistence(timeout: 5))
        expectText("かか漢字送り漢字")
    }

    func testTutorialInSKKMode() {
        choose("通常フリック", "変換開始から入力した文字だけ", "大西配列キーボード", "ダイアラ")
        openTutorial()
        let correct = app.descendants(matching: .any)["tutorial-correct"].firstMatch
        // 変換の途中でとばしても、読みが次の課題に残らない。
        tap("▽変換", "か")
        app.buttons["tutorial-next"].tap()
        Thread.sleep(forTimeInterval: 1)
        tap("な")
        XCTAssertEqual(app.textFields["tutorial-field"].value as? String, "な")
        tap("⌫")

        tap("▽変換", "か")
        flick("わ", dy: -1)
        flick("さ", dx: -1)
        tap("小゛゜")
        select("漢字")
        // 選んだだけでは、まだできたことにしない。
        XCTAssertFalse(correct.exists)
        capture("tutorial-selecting")
        tap("改行")
        finishLesson("convert")

        tap("▽変換")
        flick("あ", dy: 1)
        flick("か", dy: -1)
        tap("▽変換")
        flick("ら", dx: -1)
        select("送り")
        tap("ま")
        flick("さ", dy: -1)
        finishLesson("okuri")

        flick("ABC", dy: 1)
        tap("カ", "ナ")
        flick("ABC", dy: 1)
        tap("た", "小゛゜")
        finishLesson("katakana")

        let space = key("空白").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        space.press(forDuration: 0.02, thenDragTo: space.withOffset(CGVector(dx: -22, dy: 0)))
        tap("な")
        finishLesson("cursor")

        tap("ABC", "h", "i", "123", "1", "あいう", "か")
        XCTAssertTrue(correct.waitForExistence(timeout: 5))
        app.buttons["tutorial-next"].tap()
        XCTAssertTrue(app.buttons["使い方の練習"].waitForExistence(timeout: 5))
    }

    func testTutorialInStandardModeWithRomaji() {
        choose("大西配列キーボード（ローマ字入力）", "入力した文字すべて", "小西配列フリック", "専用キーボード")
        openTutorial()
        tap("k", "a", "n", "j", "i")
        select("漢字")
        tap("改行")
        finishLesson("standard-convert")
        tap("カナ", "k", "a", "n", "a", "かな", "d", "a", "改行")
        finishLesson("standard-katakana")
    }
}
