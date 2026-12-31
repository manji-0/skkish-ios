import Foundation
import SkkishCore
import Testing
@testable import SkkishConversion

/// Mozcの学習の保存先はプロセスで1つなので、順に実行する。
@Suite(.serialized) struct MozcConverterTests {
    private func makeConverter() throws -> MozcConverter {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SkkishTests-\(UUID().uuidString)")
        return try MozcConverter(profileDirectory: directory)
    }

    @Test(arguments: [
        ("かんじ", "漢字"), ("ずいはんかんしゅ", "随伴関手"), ("こうばいこうかほう", "勾配降下法"), ("おくりがな", "送り仮名"), ("きょうはいいてんきですね", "今日はいい天気ですね"), ("たべる", "食べる"),
    ])
    func offersTheExpectedConversion(kana: String, expected: String) throws {
        let candidates = try makeConverter().candidates(for: Reading(stem: kana))
        let match = try #require(candidates.first { $0.text == expected })
        #expect(match.consumed == kana.count)
        #expect(match.id < 5)
    }

    @Test(arguments: [("さんじゅっぷん", "30分"), ("にせんにじゅうねん", "2020年"), ("ひとり", "一人"), ("じゅうぶん", "十分"), ("いちばん", "一番")])
    func numbersComeFirstInTheUsualNotation(kana: String, expected: String) throws {
        #expect(try makeConverter().candidates(for: Reading(stem: kana)).first?.text == expected)
    }

    @Test func partialCandidatesReportTheKanaTheyConsume() throws {
        let kana = "きょうはいいてんきですね"
        let candidates = try makeConverter().candidates(for: Reading(stem: kana))
        let partial = try #require(candidates.first { $0.text == "今日は" })
        #expect(partial.consumed == 4)
        #expect(candidates.allSatisfy { (1...kana.count).contains($0.consumed) })
    }

    @Test func engineConvertsSentencePieceByPiece() throws {
        let engine = InputEngine(mode: .standard, converter: try makeConverter())
        for character in "きょうはいいてんき" { _ = engine.handle(.kana(String(character))) }
        let index = try #require(engine.candidates.firstIndex { $0.text == "今日は" })
        #expect(engine.selectCandidate(at: index).contains(.insert("今日は")))
        #expect(engine.phase == .composing(Reading(stem: "いいてんき")))
        #expect(engine.candidates.contains { $0.text == "いい天気" })
    }

    @Test func committedCandidateIsLearned() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SkkishTests-\(UUID().uuidString)")
        let first = try MozcConverter(profileDirectory: directory)
        let candidates = first.candidates(for: Reading(stem: "かんじ"))
        #expect(candidates.first?.text == "感じ")
        first.didCommit(try #require(candidates.first { $0.text == "漢字" }))
        first.endComposition()
        try first.saveLearning()

        let second = try MozcConverter(profileDirectory: directory)
        #expect(second.candidates(for: Reading(stem: "かんじ")).first?.text == "漢字")
    }

    /// 「使い方の練習」で、かなのまま確定させる文字。
    @Test(arguments: ["だ", "な", "か"])
    func singleKanaInTheTutorialStaysAsIs(kana: String) throws {
        #expect(try makeConverter().candidates(for: Reading(stem: kana)).first?.text == kana)
    }

    @Test func readingWithoutCandidatesCanStillBeSelected() throws {
        let engine = InputEngine(mode: .standard, converter: try makeConverter())
        _ = engine.handle(.kana("々"))
        _ = engine.handle(.space(" "))
        #expect(engine.handle(.enter).contains(.insert("々")))
        #expect(engine.phase == .idle)
    }

    /// 長い読みは前から順に変換し、1文字も失わない。
    @Test func longReadingIsConvertedFromTheFront() throws {
        let engine = InputEngine(mode: .standard, converter: try makeConverter())
        let limit = MozcConverter.maximumReadingLength
        let kana = String(repeating: "しょうかい", count: limit / 5) + "あした"
        for character in kana { _ = engine.handle(.kana(String(character))) }
        #expect(engine.markedText.hasSuffix("あした"))
        #expect(engine.candidates.allSatisfy { $0.consumed <= limit })
        let whole = try #require(engine.candidates.firstIndex { $0.consumed == limit })
        _ = engine.selectCandidate(at: whole)
        #expect(engine.phase == .composing(Reading(stem: "あした")))
        #expect(engine.candidates.contains { $0.text == "明日" })
    }
}
