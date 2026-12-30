import Foundation
import Testing
@testable import SkkishCore

private let sample = """
;; -*- mode: fundamental; coding: euc-jp -*-
;; okuri-ari entries.
よm /読/詠;和歌を詠む/
おくr /送;(send)/贈;(present) 賞を贈る/遅/[り/送/]/
いt /言/行/
かんj /感/
かk /書/
;; okuri-nasi entries.
かんじ /漢字/幹事;manager/感じ/
かんじょう /感情/
かぶ /株/(株)/
おくり /送り/
だい# /第#3/第#1/第#0/第#4/
#にん /#3人/#0人/
io /(concat "I\\057O");入出力/(skk-current-date)/
ほん /本/
"""

private func makeDictionary() throws -> SKKDictionary {
    try SKKDictionary(compiled: SKKDictionary.compile(#require(sample.data(using: .japaneseEUC))))
}

@Suite struct SKKDictionaryTests {
    @Test func findsEveryEntryInItsOwnSection() throws {
        let dictionary = try makeDictionary()
        #expect(dictionary.candidates(for: "かんじ", in: .plain).map(\.word) == ["漢字", "幹事", "感じ"])
        #expect(dictionary.candidates(for: "かんじ", in: .plain)[1].annotation == "manager")
        #expect(dictionary.candidates(for: "おくr", in: .okuri).map(\.word) == ["送", "贈", "遅"])
        #expect(dictionary.candidates(for: "ほん", in: .plain).map(\.word) == ["本"])
        #expect(dictionary.candidates(for: "よm", in: .okuri).map(\.word) == ["読", "詠"])
        #expect(dictionary.candidates(for: "おくr", in: .plain).isEmpty)
        #expect(dictionary.candidates(for: "かん", in: .plain).isEmpty)
        #expect(dictionary.candidates(for: "んんん", in: .plain).isEmpty)
    }

    @Test func decodesConcatAndDropsOtherLisp() throws {
        let dictionary = try makeDictionary()
        #expect(dictionary.candidates(for: "io", in: .plain) == [SKKCandidate(word: "I/O", annotation: "入出力")])
        #expect(dictionary.candidates(for: "かぶ", in: .plain).map(\.word) == ["株", "(株)"])
    }

    @Test func rejectsDataThatIsNotADictionary() {
        #expect(throws: SKKDictionaryError.self) { try SKKDictionary.compile(Data("<html>404</html>".utf8)) }
        #expect(throws: SKKDictionaryError.self) { try SKKDictionary(compiled: Data("abc".utf8)) }
    }

    @Test(arguments: [
        ("#0", "1024", "1024"), ("#1", "1024", "１０２４"), ("#2", "1024", "一〇二四"), ("#3", "1024", "千二十四"),
        ("#3", "10000", "一万"), ("#3", "0", "〇"), ("#5", "1024", "壱千弐拾四"), ("#8", "1234567", "1,234,567"), ("#9", "34", "３四"),
    ])
    func formatsNumbers(word: String, number: String, expected: String) {
        #expect(SKKNumber.fill(word, with: [number]) == expected)
    }

    /// 本物のSKK-JISYO.Lでの確認。`SKK_JISYO_L`に辞書のパスを渡したときだけ動く。
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SKK_JISYO_L"] != nil))
    func everyEntryOfTheRealDictionaryIsFound() throws {
        let path = try #require(ProcessInfo.processInfo.environment["SKK_JISYO_L"])
        let source = try Data(contentsOf: URL(filePath: path))
        let dictionary = try SKKDictionary(compiled: SKKDictionary.compile(source))
        let text = try #require(String(data: source, encoding: .japaneseEUC))
        var section = SKKDictionary.Section.okuri
        var count = 0
        var missing: [String] = []
        text.enumerateLines { line, _ in
            if line.hasPrefix(";; okuri-nasi") { section = .plain }
            guard !line.hasPrefix(";"), let space = line.firstIndex(of: " ") else { return }
            count += 1
            let key = String(line[..<space])
            if dictionary.candidates(for: key, in: section).isEmpty { missing.append(key) }
        }
        #expect(count == 175_791)
        #expect(missing.isEmpty, "\(missing.prefix(10))")
    }
}

@Suite struct SKKConverterTests {
    private let userURL = FileManager.default.temporaryDirectory.appending(path: "SkkishTests-\(UUID().uuidString)/user.json")

    private func makeConverter() throws -> SKKConverter {
        SKKConverter(dictionary: try makeDictionary(), userDictionary: SKKUserDictionary(url: userURL))
    }

    private func texts(_ stem: String, okuri: String? = nil) throws -> [String] {
        try makeConverter().candidates(for: Reading(stem: stem, okuri: okuri)).map(\.text)
    }

    @Test func explicitOkuriganaUsesOnlyOkuriEntries() throws {
        #expect(try texts("おく", okuri: "り") == ["送り", "贈り", "遅り", "オクリ", "おくり"])
        #expect(try texts("い", okuri: "った").prefix(2) == ["言った", "行った"])
        #expect(try texts("か", okuri: "く").first == "書く")
    }

    @Test func okuriganaIsInferredWhenNotMarked() throws {
        #expect(try texts("おくり") == ["送り", "贈り", "遅り", "オクリ", "おくり"])
        #expect(try texts("よむ").prefix(2) == ["読む", "詠む"])
        #expect(try texts("かんじ").prefix(3) == ["漢字", "幹事", "感じ"])
    }

    @Test func numbersFillTheTemplate() throws {
        #expect(try texts("だい12") == ["第十二", "第１２", "第12", "ダイ12", "だい12"])
        #expect(try texts("5にん").prefix(2) == ["五人", "5人"])
    }

    @Test func committedCandidateComesFirstNextTime() throws {
        let first = try makeConverter()
        let reading = Reading(stem: "おく", okuri: "る")
        first.didCommit(try #require(first.candidates(for: reading).first { $0.text == "贈る" }))
        try first.saveLearning()
        let second = try makeConverter()
        #expect(second.candidates(for: Reading(stem: "おく", okuri: "り")).first?.text == "贈り")
        #expect(second.candidates(for: Reading(stem: "おく", okuri: "り")).first?.annotation == "(present) 賞を贈る")
        #expect(second.candidates(for: Reading(stem: "かんじ")).first?.text == "漢字")
    }

    @Test func registeredWordsComeFirstAndPersist() throws {
        let first = try makeConverter()
        first.register("幹時", for: Reading(stem: "かんじ"))
        first.register("ググ", for: Reading(stem: "ぐぐ", okuri: "る"))
        try first.saveLearning()
        let second = try makeConverter()
        #expect(second.candidates(for: Reading(stem: "かんじ")).map(\.text).prefix(2) == ["幹時", "漢字"])
        #expect(second.candidates(for: Reading(stem: "ぐぐ", okuri: "り")).first?.text == "ググり")
        #expect(!second.canRegisterWord(for: Reading()))
    }

    /// 別のアプリで開いたキーボードは、同じ個人辞書をそれぞれのメモリに持つ。
    @Test func keyboardsOpenAtTheSameTimeKeepEachOthersWords() throws {
        let reading = Reading(stem: "かんじ")
        let first = try makeConverter(), second = try makeConverter()
        first.register("幹時", for: reading)
        try first.saveLearning()
        second.register("翻", for: Reading(stem: "ほん"))
        second.reloadUserDictionary()
        #expect(second.candidates(for: reading).first?.text == "幹時")
        try second.saveLearning()
        let third = try makeConverter()
        #expect(third.candidates(for: reading).first?.text == "幹時")
        #expect(third.candidates(for: Reading(stem: "ほん")).first?.text == "翻")
    }

    @Test func onlyWordsMissingFromTheDictionaryAreListedAndRemoved() throws {
        let reading = Reading(stem: "かんじ")
        let first = try makeConverter()
        first.didCommit(try #require(first.candidates(for: reading).first { $0.text == "感じ" }))
        first.register("幹時", for: reading)
        first.register("ググ", for: Reading(stem: "ぐぐ", okuri: "る"))
        try first.saveLearning()

        let second = try makeConverter()
        #expect(second.registeredWords.map(\.displayWord) == ["幹時", "ググ〜"])
        #expect(second.registeredWords.map(\.displayReading) == ["かんじ", "ぐぐ〜"])
        second.remove(try #require(second.registeredWords.first))
        try second.saveLearning()
        // 先に開いていたキーボードが、別の語を保存しても復活しない。
        first.register("翻", for: Reading(stem: "ほん"))
        try first.saveLearning()

        let third = try makeConverter()
        #expect(third.registeredWords.map(\.displayWord) == ["ググ〜", "翻"])
        #expect(third.candidates(for: reading).map(\.text).prefix(2) == ["感じ", "漢字"])
    }

    @Test func brokenUserDictionaryIsKeptAside() throws {
        let directory = userURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: userURL)
        let converter = try makeConverter()
        converter.register("幹時", for: Reading(stem: "かんじ"))
        try converter.saveLearning()
        #expect(try makeConverter().candidates(for: Reading(stem: "かんじ")).first?.text == "幹時")
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        #expect(try files.contains { try Data(contentsOf: $0) == Data("broken".utf8) })
    }

    @Test func termsFollowTheMainDictionary() throws {
        let terms = try SKKDictionary(compiled: Data("!skkish-dictionary-1\nnかんじ /漢字/環指/\nnとつほう /凸包/\n".utf8))
        let converter = SKKConverter(
            dictionary: try makeDictionary(), terms: terms, userDictionary: SKKUserDictionary(url: userURL)
        )
        let candidates = converter.candidates(for: Reading(stem: "かんじ"))
        #expect(candidates.map(\.text).prefix(4) == ["漢字", "幹事", "感じ", "環指"])
        // 用語を確定しても、登録した単語とはみなさない。
        converter.didCommit(try #require(candidates.first { $0.text == "環指" }))
        #expect(converter.candidates(for: Reading(stem: "かんじ")).first?.text == "環指")
        #expect(converter.registeredWords.isEmpty)
        #expect(converter.candidates(for: Reading(stem: "とつほう")).first?.text == "凸包")
    }

    @Test func usualKatakanaComesFirst() throws {
        let terms = try SKKDictionary(compiled: Data("!skkish-dictionary-1\nnおくり /オクリ/\nnばぐ /バグ/\nnでーたつうしん /データ通信/\n".utf8))
        let converter = SKKConverter(
            dictionary: try makeDictionary(), terms: terms, userDictionary: SKKUserDictionary(url: userURL)
        )
        func first(_ stem: String) -> String? { converter.candidates(for: Reading(stem: stem)).first?.text }
        #expect(first("いんすとーる") == "インストール")
        #expect(first("ばぐ") == "バグ")
        #expect(first("かんじ") == "漢字")
        #expect(first("でーたつうしん") == "データ通信")

        // 送り仮名の付く語を選んだら、次からカタカナを割り込ませない。
        let candidates = converter.candidates(for: Reading(stem: "おくり"))
        #expect(candidates.first?.text == "オクリ")
        converter.didCommit(try #require(candidates.first { $0.text == "贈り" }))
        #expect(first("おくり") == "送り")
    }

    @Test func committedKatakanaIsLearnedButNotListed() throws {
        let converter = try makeConverter()
        let katakana = try #require(converter.candidates(for: Reading(stem: "かんじ")).first { $0.text == "カンジ" })
        converter.didCommit(katakana)
        #expect(converter.candidates(for: Reading(stem: "かんじ")).first?.text == "カンジ")
        #expect(converter.registeredWords.isEmpty)
    }

    @Test func worksWithoutADictionary() {
        let converter = SKKConverter(dictionary: nil, userDictionary: SKKUserDictionary(url: userURL))
        #expect(converter.candidates(for: Reading(stem: "ほん")).map(\.text) == ["ホン", "ほん"])
    }
}
