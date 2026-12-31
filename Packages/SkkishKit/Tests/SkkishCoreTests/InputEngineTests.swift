import Foundation
import Testing
@testable import SkkishCore

/// 「かんじ→漢字、かん→感」のような小さな辞書。先頭一致で部分候補も返す。
private final class FakeConverter: KanaKanjiConverting {
    static let words = [("かんじ", "漢字"), ("かんじ", "感じ"), ("かん", "缶"), ("ほん", "本"), ("ほ", "穂")]
    var committed: [String] = []

    func candidates(for reading: Reading) -> [ConversionCandidate] {
        let kana = reading.kana
        let found = Self.words.filter { kana.hasPrefix($0.0) }
        return found.enumerated().map { ConversionCandidate(id: $0, text: $1.1, consumed: $1.0.count) }
            + [ConversionCandidate(id: found.count, text: kana, consumed: kana.count, isFallback: true)]
    }
    func didCommit(_ candidate: ConversionCandidate) { committed.append(candidate.text) }
    var registered: [String] = []
    func canRegisterWord(for reading: Reading) -> Bool { !reading.kana.isEmpty }
    func register(_ word: String, for reading: Reading) { registered.append("\(reading.stem)/\(reading.okuri ?? "")/\(word)") }
    func endComposition() {}
    func saveLearning() {}
}

/// エンジンの編集を文書に適用し、利用者から見える文字列を確かめる。
private final class Editor {
    var document = ""
    var marked = ""
    let converter = FakeConverter()
    let engine: InputEngine

    init(_ mode: ConversionMode) { engine = InputEngine(mode: mode, converter: converter) }
    /// SKK辞書による変換を使う。
    init(dictionary: String) throws {
        let user = FileManager.default.temporaryDirectory.appending(path: "SkkishTests-\(UUID().uuidString)/user.json")
        engine = InputEngine(mode: .skk, converter: SKKConverter(
            dictionary: try SKKDictionary(compiled: Data("!skkish-dictionary-1\n\(dictionary)".utf8)),
            userDictionary: SKKUserDictionary(url: user)
        ))
    }

    func apply(_ edits: [DocumentEdit]) {
        for edit in edits {
            switch edit {
            case .setMarked(let text): marked = text
            case .insert(let text): document += text
            case .deleteBackward: _ = document.popLast()
            case .moveCursor: break
            }
        }
    }
    func send(_ actions: InputAction...) {
        for action in actions { apply(engine.handle(action, contextBefore: document)) }
    }
    func select(_ text: String) {
        guard let index = engine.candidates.firstIndex(where: { $0.text == text }) else {
            Issue.record("候補に\(text)がない: \(engine.candidates.map(\.text))")
            return
        }
        apply(engine.selectCandidate(at: index))
    }
    func kana(_ text: String) { for character in text { send(.kana(String(character))) } }
    func romaji(_ text: String) { for character in text { send(.romaji(character)) } }
}

@Suite struct SKKModeTests {
    private let editor = Editor(.skk)

    @Test func kanaWithoutStartKeyIsInsertedDirectly() {
        editor.kana("かんじ")
        #expect(editor.document == "かんじ")
        #expect(editor.marked.isEmpty)
        #expect(editor.engine.candidates.isEmpty)
    }

    @Test func onlyKanaAfterStartKeyIsConverted() {
        editor.kana("これは")
        editor.send(.startConversion)
        editor.kana("かんじ")
        #expect(editor.document == "これは")
        #expect(editor.marked == "漢字")
        editor.select("感じ")
        #expect(editor.document == "これは感じ")
        #expect(editor.converter.committed == ["感じ"])
        editor.kana("です")
        #expect(editor.document == "これは感じです")
    }

    @Test func spaceSelectsCandidatesAndTheNextKanaCommits() {
        editor.send(.startConversion)
        editor.kana("かんじ")
        #expect(editor.marked == "漢字")
        editor.send(.space("　"))
        #expect(editor.marked == "感じ")
        #expect(editor.document.isEmpty)
        editor.kana("を")
        #expect(editor.document == "感じを")
        #expect(editor.converter.committed == ["感じ"])
        #expect(editor.engine.phase == .idle)

        // 候補の選択中に変換を始めると、選んでいた候補を確定して新しい読みになる。
        editor.send(.startConversion, .kana("ほん"), .space("　"), .startConversion, .kana("か"))
        #expect(editor.document == "感じを穂ん")
        #expect(editor.engine.phase == .composing(Reading(stem: "か")))
    }

    /// 大文字は、上フリックで変換を始める文字。
    @Test func pressingTheStartKeyAgainCancelsIt() {
        editor.kana("あ")
        editor.send(.startConversion, .startConversion)
        #expect(editor.engine.phase == .idle)
        editor.kana("か")
        #expect(editor.document == "あか")
    }

    /// ▽を押したあとに上フリックで打っても、取り消しにはならない。
    @Test func flickedRomajiAfterTheStartKeyStillConverts() {
        editor.send(.startConversion, .startConversionWithRomaji("k"), .romaji("a"))
        #expect(editor.engine.phase == .composing(Reading(stem: "か")))
    }

    @Test func heldKanaStartsConversionAndOkurigana() {
        editor.kana("か")
        editor.send(.startConversionWithKana("お"), .kana("く"), .startConversionWithKana("り"))
        #expect(editor.document == "か")
        #expect(editor.engine.phase == .composing(Reading(stem: "おく", okuri: "り")))
    }

    /// ▽を押したあとに長押しで打っても、取り消しにはならない。
    @Test func heldKanaAfterTheStartKeyStillConverts() {
        editor.send(.startConversion, .startConversionWithKana("か"))
        #expect(editor.engine.phase == .composing(Reading(stem: "か")))
    }

    @Test func cursorMovesTheSelectionButNotWhileTyping() {
        editor.send(.startConversion)
        editor.kana("かんじ")
        editor.send(.cursor(1))
        #expect(editor.marked == "漢字")
        #expect(editor.engine.phase == .composing(Reading(stem: "かんじ")))
        editor.send(.space("　"))
        #expect(editor.marked == "感じ")
        editor.send(.cursor(-1))
        #expect(editor.marked == "漢字")
        #expect(editor.document.isEmpty)
    }

    @Test(arguments: [
        ("Kanji", Reading(stem: "かんじ")), ("OkuRi", Reading(stem: "おく", okuri: "り")),
        ("ITta", Reading(stem: "い", okuri: "った")), ("ShinJi", Reading(stem: "しん", okuri: "じ")),
        ("OmoU", Reading(stem: "おも", okuri: "う")),
    ])
    func flickedRomajiStartsConversionAndOkurigana(typed: String, expected: Reading) {
        editor.romaji("wo")
        for character in typed {
            let letter = Character(character.lowercased())
            editor.send(character.isUppercase ? .startConversionWithRomaji(letter) : .romaji(letter))
        }
        #expect(editor.document == "を")
        #expect(editor.engine.phase == .composing(expected))
    }

    @Test func okuriganaCanBeRestartedAfterDeletingIt() {
        editor.send(.startConversion)
        editor.kana("おく")
        editor.send(.startConversion, .kana("ら"), .backspace, .startConversion, .kana("り"))
        #expect(editor.engine.phase == .composing(Reading(stem: "おく", okuri: "り")))
    }

    @Test func startKeyWhileComposingMarksOkurigana() {
        editor.send(.startConversion)
        editor.kana("おく")
        editor.send(.startConversion)
        #expect(editor.engine.phase == .composing(Reading(stem: "おく", okuri: "")))
        editor.kana("か")
        editor.send(.transformKana)
        #expect(editor.engine.phase == .composing(Reading(stem: "おく", okuri: "が")))
        #expect(editor.marked == "おくが")
        editor.send(.backspace, .backspace)
        #expect(editor.engine.phase == .composing(Reading(stem: "おく")))
        #expect(editor.document.isEmpty)
    }

    @Test func punctuationCommitsTheFirstCandidate() {
        editor.send(.startConversion)
        editor.kana("かんじ")
        editor.send(.text("、"))
        #expect(editor.document == "漢字、")
        #expect(editor.engine.phase == .idle)
    }

    @Test func digitsCanStartAReading() {
        editor.send(.startConversion, .text("5"))
        editor.kana("にん")
        #expect(editor.engine.phase == .composing(Reading(stem: "5にん")))
    }

    @Test func backspaceOnEmptyCompositionCancelsWithoutDeleting() {
        editor.kana("あ")
        editor.send(.startConversion)
        editor.kana("か")
        editor.send(.backspace)
        #expect(editor.engine.phase == .composing(Reading()))
        editor.send(.backspace)
        #expect(editor.engine.phase == .idle)
        #expect(editor.document == "あ")
    }

    @Test func enterCommitsTheFirstCandidateWithoutNewline() {
        editor.send(.startConversion)
        editor.kana("かんじ")
        editor.send(.enter)
        #expect(editor.document == "漢字")
        editor.send(.enter)
        #expect(editor.document == "漢字\n")
    }

    @Test func transformChangesAlreadyInsertedKana() {
        editor.kana("は")
        editor.send(.transformKana)
        #expect(editor.document == "ば")
        editor.send(.transformKana)
        #expect(editor.document == "ぱ")
        editor.send(.transformKana)
        #expect(editor.document == "は")
    }

    @Test func partialCandidateKeepsConvertingTheRest() {
        editor.send(.startConversion)
        editor.kana("かんほん")
        editor.apply(editor.engine.selectCandidate(at: 0))
        #expect(editor.document == "缶")
        #expect(editor.marked == "本")
        editor.select("本")
        #expect(editor.document == "缶本")
        #expect(editor.engine.phase == .idle)
    }

    @Test func romajiShowsPendingConsonantThenInsertsKana() {
        editor.romaji("k")
        #expect(editor.marked == "k")
        #expect(editor.document.isEmpty)
        editor.romaji("a")
        #expect(editor.marked.isEmpty)
        #expect(editor.document == "か")
        editor.send(.startConversion)
        editor.romaji("hon")
        #expect(editor.marked == "本")
        editor.select("本")
        #expect(editor.marked.isEmpty)
        editor.romaji("wo")
        #expect(editor.document == "か本を")
    }

    @Test func trailingNIsOnlyProvisionallyConverted() {
        editor.send(.startConversion)
        editor.romaji("hon")
        #expect(editor.engine.candidates.contains { $0.text == "本" })
        editor.send(.backspace)
        #expect(editor.engine.candidates.map(\.text) == ["穂", "ほ"])
        editor.romaji("na")
        #expect(editor.engine.phase == .composing(Reading(stem: "ほな")))
        #expect(!editor.engine.candidates.contains { $0.text == "本" })
    }

    @Test func discardLeavesNoState() {
        editor.send(.startConversion)
        editor.kana("かん")
        editor.engine.discard()
        editor.marked = ""
        editor.kana("あ")
        #expect(editor.document == "あ")
    }
}

@Suite struct WordRegistrationTests {
    private let editor = Editor(.skk)

    private func start(_ kana: String) {
        editor.kana("あ")
        editor.send(.startConversion)
        editor.kana(kana)
        editor.apply(editor.engine.startRegistration())
    }

    @Test func typedAndConvertedTextBecomesTheWord() {
        start("ほんかん")
        #expect(editor.marked == "ほんかん【】")
        editor.send(.startConversion)
        editor.kana("ほん")
        #expect(editor.marked == "ほんかん【本】")
        #expect(!editor.engine.canRegisterWord)
        editor.select("本")
        editor.apply(editor.engine.commitComposition())
        editor.send(.text("X"), .text("Y"), .backspace)
        #expect(editor.marked == "ほんかん【本X】")
        #expect(editor.document == "あ")
        editor.send(.enter)
        #expect(editor.converter.registered == ["ほんかん//本X"])
        #expect(editor.document == "あ本X")
        #expect(editor.marked.isEmpty)
        editor.kana("い")
        #expect(editor.document == "あ本Xい")
    }

    @Test func okuriganaIsAddedAfterTheWord() {
        editor.send(.startConversion)
        editor.kana("ぐぐ")
        editor.send(.startConversion)
        editor.kana("る")
        editor.apply(editor.engine.startRegistration())
        editor.kana("は")
        editor.send(.transformKana, .enter)
        #expect(editor.converter.registered == ["ぐぐ/る/ば"])
        #expect(editor.document == "ばる")
    }

    @Test(arguments: [InputAction.enter, .backspace])
    func leavingTheWordEmptyReturnsToTheReading(action: InputAction) {
        start("かん")
        editor.send(action)
        #expect(editor.engine.phase == .composing(Reading(stem: "かん")))
        #expect(editor.marked == "缶")
        #expect(editor.document == "あ")
        #expect(editor.converter.registered.isEmpty)
        #expect(editor.engine.canRegisterWord)
    }

    @Test func closingTheKeyboardKeepsTheReading() {
        start("かん")
        editor.kana("い")
        editor.apply(editor.engine.commitAll())
        #expect(editor.document == "あかん")
        #expect(editor.engine.registration == nil)
        #expect(editor.converter.registered.isEmpty)
    }

    @Test func registeringIncludesATrailingN() {
        editor.send(.startConversion)
        editor.romaji("kan")
        editor.apply(editor.engine.startRegistration())
        #expect(editor.engine.registration?.reading == Reading(stem: "かん"))
        #expect(editor.marked == "かん【】")
    }
}

@Suite struct StandardModeTests {
    private let editor = Editor(.standard)

    @Test func everyKanaIsConverted() {
        editor.kana("かんじ")
        #expect(editor.document.isEmpty)
        #expect(editor.marked == "漢字")
        editor.send(.space("　"), .enter)
        #expect(editor.document == "感じ")
    }

    @Test func typingWhileSelectingStartsNextComposition() {
        editor.kana("かんじ")
        editor.send(.space("　"))
        editor.kana("ほん")
        #expect(editor.document == "感じ")
        #expect(editor.marked == "本")
    }

    @Test func startKeyDoesNothing() {
        editor.kana("か")
        editor.send(.startConversion)
        #expect(editor.marked == "か")
        #expect(editor.document.isEmpty)
    }

    @Test func deletingAllKanaReturnsToIdle() {
        editor.kana("か")
        editor.send(.backspace)
        #expect(editor.engine.phase == .idle)
        #expect(editor.marked.isEmpty)
    }

    @Test func punctuationJoinsComposition() {
        editor.kana("ほん")
        editor.send(.text("、"))
        #expect(editor.marked == "本、")
        editor.apply(editor.engine.commitAll())
        #expect(editor.document == "本、")
    }

    @Test func backspaceWhileSelectingReturnsToTheFirstCandidate() {
        editor.kana("かんじ")
        editor.send(.space("　"), .backspace)
        #expect(editor.marked == "漢字")
        #expect(editor.document.isEmpty)
    }
}

@Suite struct RomajiTests {
    @Test(arguments: [
        ("kyouhaiitenki", "きょうはいいてんき"), ("gakkou", "がっこう"), ("shinnyuu", "しんゆう"),
        ("konnnichiha", "こんにちは"), ("matcha", "まっちゃ"), ("sinbun", "しんぶん"), ("hon", "ほん"),
        ("fairu", "ふぁいる"), ("zyagaimo", "じゃがいも"), ("xtu", "っ"), ("kbu", "ぶ"),
    ])
    func converts(romaji: String, kana: String) {
        var converter = RomajiConverter()
        let output = romaji.map { converter.input($0) }.joined() + converter.finish()
        #expect(output == kana)
    }
}

@Suite struct KatakanaModeTests {
    private func toggle(_ editor: Editor) { editor.apply(editor.engine.toggleKatakana()) }

    @Test(arguments: ConversionMode.allCases)
    func kanaIsInsertedInKatakana(mode: ConversionMode) {
        let editor = Editor(mode)
        toggle(editor)
        editor.kana("かう")
        editor.send(.transformKana, .transformKana, .kana("ー"), .text("、"))
        #expect(editor.document == "カヴー、")
        #expect(editor.marked == "")
        toggle(editor)
        #expect(!editor.engine.isKatakana)
    }

    @Test func romajiIsInsertedInKatakana() {
        let editor = Editor(.skk)
        toggle(editor)
        editor.romaji("kyatto")
        #expect(editor.document == "キャット")
        editor.romaji("n")
        toggle(editor)
        editor.romaji("ka")
        #expect(editor.document == "キャットンか")
    }

    @Test func conversionStillWorksInKatakanaMode() {
        let editor = Editor(.skk)
        toggle(editor)
        editor.send(.startConversion)
        editor.kana("かんじ")
        #expect(editor.marked == "漢字")
        editor.select("漢字")
        editor.send(.startConversion)
        editor.kana("ほん")
        editor.send(.enter)
        #expect(editor.document == "漢字本")
    }

    @Test(arguments: ConversionMode.allCases)
    func togglingWhileComposingCommitsTheReadingInKatakana(mode: ConversionMode) {
        let editor = Editor(mode)
        editor.send(.startConversion)
        editor.kana("かんじ")
        toggle(editor)
        #expect(editor.document == "カンジ")
        #expect(editor.marked == "")
        #expect(editor.engine.phase == .idle)
        #expect(!editor.engine.isKatakana)
    }

    @Test func togglingRightAfterStartingConversionEntersTheMode() {
        let editor = Editor(.skk)
        editor.send(.startConversion)
        toggle(editor)
        #expect(editor.engine.isKatakana)
        #expect(editor.engine.phase == .idle)
    }
}

@Suite struct OkuriganaSelectionTests {
    private let editor: Editor

    init() throws {
        editor = try Editor(dictionary: "aいt /言/行/\naおくr /送/贈/\naおよg /泳/\naかg /嗅/\naかk /書/\naよn /読/\n")
    }

    /// 「*」は変換開始のキー、「゛」は「小゛゜」のキー。
    private func type(_ keys: String) {
        for key in keys {
            switch key {
            case "*": editor.send(.startConversion)
            case "゛": editor.send(.transformKana)
            default: editor.send(.kana(String(key)))
            }
        }
    }

    @Test(arguments: [
        ("*おく*り", "", "送り"), ("*おく*りま", "送りま", ""),
        ("*か*く", "", "書く"), ("*か*く゛", "", "嗅ぐ"), ("*およ*く", "", "およく"), ("*およ*く゛", "", "泳ぐ"),
        ("*い*つ゛", "", "言っ"), ("*い*つ゛た", "", "言った"), ("*い*つ゛たら", "言ったら", ""),
        ("*おく*り*か*く", "送り", "書く"),
    ])
    func firstCandidateIsSelectedOnceTheOkuriganaIsTyped(keys: String, document: String, marked: String) {
        type(keys)
        #expect(editor.document == document)
        #expect(editor.marked == marked)
    }

    @Test func romajiShowsAndKeepsTheNextConsonant() {
        editor.send(.startConversionWithRomaji("y"), .romaji("o"), .startConversionWithRomaji("n"), .romaji("d"))
        #expect(editor.marked == "読んd")
        editor.send(.romaji("a"))
        #expect(editor.document == "読んだ")
        #expect(editor.marked == "")
    }

    @Test func otherCandidatesAndRegistrationAreStillAvailable() {
        type("*おく*り")
        editor.send(.space("　"))
        #expect(editor.marked == "贈り")
        editor.send(.backspace)
        #expect(editor.engine.phase == .composing(Reading(stem: "おく", okuri: "り")))

        #expect(editor.marked == "送り")
        // 先頭の候補が見えているときは、読みを1文字ずつ消す。
        editor.send(.backspace)
        #expect(editor.engine.phase == .composing(Reading(stem: "おく", okuri: "")))
        type("り")
        #expect(editor.engine.canRegisterWord)
        editor.apply(editor.engine.startRegistration())
        type("オク")
        editor.send(.enter)
        #expect(editor.document == "オクり")
    }
}

/// 読みの途中で変換開始を押したとき、送り仮名と次の語のどちらになるか。
@Suite struct NextWordTests {
    private let editor: Editor

    init() throws {
        editor = try Editor(dictionary: "aおくr /送/\naさわg /騒/\nnおく /奥/\nnかんじ /漢字/感じ/\nnさわ /沢/\nnへんかん /変換/\n")
    }

    /// 「*」は変換開始のキー、「゛」は「小゛゜」のキー。
    private func type(_ keys: String) {
        for key in keys {
            switch key {
            case "*": editor.send(.startConversion)
            case "゛": editor.send(.transformKana)
            default: editor.send(.kana(String(key)))
            }
        }
    }

    @Test(arguments: [
        ("*かんじ*へんかん", "漢字", "変換"), ("*おく*り", "", "送り"), ("*おく*へ", "奥", "へ"),
        // 濁点を付けると送り仮名になりうるときは、次の語とみなさない。
        ("*さわ*く゛", "", "騒ぐ"), ("*さわ*へ", "沢", "へ"),
        // 語にならない読みでは、登録できるように送り仮名のままにする。
        ("*ぐぐ*る", "", "ぐぐる"),
    ])
    func startKeyChoosesByTheDictionary(keys: String, document: String, marked: String) {
        type(keys)
        #expect(editor.document == document)
        #expect(editor.marked == marked)
    }

    /// 送り仮名の付く語がなければ、次の文字を待たずに確定して候補を消す。
    @Test func startKeyCommitsAtOnceWhenNoOkuriganaIsPossible() {
        type("*かんじ*")
        #expect(editor.document == "漢字")
        #expect(editor.engine.candidates.isEmpty)
        #expect(editor.engine.phase == .composing(Reading()))
        // 押し間違えたら、もう一度押して取り消し、選び直せる。
        type("*")
        #expect(editor.engine.undoableCommit?.text == "漢字")
        type("*おく*")
        #expect(editor.engine.phase == .composing(Reading(stem: "おく", okuri: "")))
        #expect(editor.marked == "奥")
    }

    @Test func theWordCommittedByTheNextOneIsLearnedAndUndoable() {
        type("*かんじ")
        editor.send(.space("　"), .enter)
        type("*かんじ*へんかん")
        #expect(editor.document == "感じ感じ")
        editor.send(.enter)
        #expect(editor.document == "感じ感じ変換")
        editor.apply(editor.engine.undoCommit())
        #expect(editor.document == "感じ感じ")
        #expect(editor.marked == "変換")
    }

    @Test func unknownReadingsStayInHiragana() {
        type("*ぬるぽ")
        #expect(editor.marked == "ぬるぽ")
        editor.send(.enter)
        #expect(editor.document == "ぬるぽ")
    }
}

/// 実際のキー配列にあるすべての入力をでたらめな順に打ち、状態が壊れないことを確かめる。
@Suite struct UndoCommitTests {
    private let editor: Editor

    init() throws { editor = try Editor(dictionary: "aおくr /送/贈/\nかんじ /漢字/感じ/\n") }

    private func typeOkuri() {
        editor.kana("を")
        editor.send(.startConversion)
        editor.kana("おく")
        editor.send(.startConversion)
        editor.kana("り")
    }
    private func undo() { editor.apply(editor.engine.undoCommit()) }

    @Test func anotherCandidateReplacesTheWordAndKeepsWhatFollowed() {
        typeOkuri()
        editor.kana("ます")
        #expect(editor.document == "を送ります")
        undo()
        #expect(editor.document == "を")
        #expect(editor.marked == "送ります")
        editor.send(.space("　"))
        #expect(editor.marked == "贈ります")
        editor.kana("か")
        #expect(editor.document == "を贈りますか")
        undo()
        #expect(editor.marked == "贈りますか")
        editor.send(.enter)
        #expect(editor.document == "を贈りますか")
        #expect(editor.marked.isEmpty)
    }

    @Test func theReadingCanBeCorrectedOrDeleted() {
        typeOkuri()
        editor.kana("ま")
        undo()
        editor.send(.backspace)
        #expect(editor.marked == "おくま")
        for _ in 0..<4 { editor.send(.backspace) }
        #expect(editor.document == "をま")
        #expect(editor.marked.isEmpty)
    }

    @Test func deletingWhatFollowedKeepsTheCommitUndoable() {
        typeOkuri()
        editor.kana("ま")
        editor.send(.backspace)
        undo()
        #expect(editor.document == "を")
        #expect(editor.marked == "送り")
        editor.send(.enter, .backspace)
        #expect(editor.engine.undoableCommit == nil)
        #expect(editor.document == "を送")
    }

    @Test(arguments: [InputAction.cursor(-1), .enter, .text("12345678901")])
    func movingAwayForgetsTheCommit(action: InputAction) {
        typeOkuri()
        editor.send(.enter)
        #expect(editor.engine.undoableCommit != nil)
        editor.send(action)
        #expect(editor.engine.undoableCommit == nil)
        let document = editor.document
        undo()
        #expect(editor.document == document)
    }

    @Test func aPartialConversionIsUndoneOnItsOwn() {
        let editor = Editor(.standard)
        editor.kana("かんじほん")
        editor.select("漢字")
        editor.select("本")
        editor.apply(editor.engine.undoCommit())
        #expect(editor.document == "漢字")
        #expect(editor.marked == "本")
    }
}

@Suite struct RandomInputTests {
    /// 失敗を再現できるように、種から決まる乱数を使う。
    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 32)
        }
    }

    private static let actions: [InputAction] = {
        var actions: Set<InputAction> = []
        for mode in ConversionMode.allCases {
            for japanese in JapaneseLayout.allCases {
                for face in Face.allCases {
                    let settings = KeyboardSettings(mode: mode, japaneseLayout: japanese)
                    for key in KeyLayout(LayoutContext(settings: settings, face: face)).keys {
                        let options = [key.tap] + key.flicks.values
                        for option in options + options.compactMap(\.held) {
                            if case .input(let action) = option.command { actions.insert(action) }
                        }
                    }
                }
            }
        }
        return actions.sorted { "\($0)" < "\($1)" }
    }()

    @Test(arguments: ["skk", "dictionary", "standard"], 1...20)
    func anySequenceKeepsTheStateConsistent(kind: String, seed: Int) throws {
        let editor = switch kind {
        case "dictionary": try Editor(dictionary: "aおくr /送/贈/\naかk /書/\nnか /蚊/香/\nnかんじ /漢字/感じ/\n")
        case "standard": Editor(.standard)
        default: Editor(.skk)
        }
        let engine = editor.engine
        var random = SeededGenerator(state: UInt64(seed))
        // 編集操作を混ぜる割合を変えて、長い読みも短い読みも作る。
        let typing = Double.random(in: 0.3...0.95, using: &random)
        let typed = Self.actions.filter {
            switch $0 {
            case .kana, .romaji, .startConversionWithRomaji, .startConversionWithKana: true
            default: false
            }
        }
        for step in 0..<500 {
            if Double.random(in: 0..<1, using: &random) < typing {
                editor.send(try #require(typed.randomElement(using: &random)))
            } else {
                switch Int.random(in: 0..<9, using: &random) {
                case 0: editor.apply(engine.selectCandidate(at: Int.random(in: 0..<6, using: &random)))
                case 1: editor.apply(engine.toggleKatakana())
                case 2: editor.apply(engine.startRegistration())
                case 3: editor.apply(engine.commitComposition())
                case 4: editor.apply(engine.undoCommit())
                default: editor.send(try #require(Self.actions.randomElement(using: &random)))
                }
            }
            try #require(editor.marked == engine.markedText, "手順\(step)")
            if let commit = engine.undoableCommit {
                try #require(editor.document.hasSuffix(commit.documentText), "手順\(step)")
            }
            switch engine.phase {
            case .idle: try #require(engine.candidates.isEmpty, "手順\(step)")
            case .composing(let reading): try #require(reading.kana.isEmpty || !engine.candidates.isEmpty, "手順\(step)")
            case .selecting(_, let index): try #require(engine.candidates.indices.contains(index), "手順\(step)")
            }
        }
        editor.apply(engine.commitAll())
        #expect(editor.marked.isEmpty)
        #expect(engine.phase == .idle && engine.registration == nil)
    }
}
