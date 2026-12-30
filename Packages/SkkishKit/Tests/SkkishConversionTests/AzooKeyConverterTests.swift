import Foundation
import SkkishCore
import Testing
@testable import SkkishConversion

@Suite struct AzooKeyConverterTests {
    private func makeConverter() throws -> AzooKeyConverter {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SkkishTests-\(UUID().uuidString)")
        return try AzooKeyConverter(memoryDirectory: directory)
    }

    @Test(arguments: [
        ("かんじ", "漢字"), ("おくりがな", "送りがな"), ("きょうはいいてんきですね", "今日はいい天気ですね"), ("たべる", "食べる"),
    ])
    func offersTheExpectedConversion(kana: String, expected: String) throws {
        let candidates = try makeConverter().candidates(for: Reading(stem: kana))
        let match = try #require(candidates.first { $0.text == expected })
        #expect(match.consumed == kana.count)
        #expect(match.id < 5)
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
        let first = try AzooKeyConverter(memoryDirectory: directory)
        let candidates = first.candidates(for: Reading(stem: "かんじ"))
        #expect(candidates.first?.text == "感じ")
        first.didCommit(try #require(candidates.first { $0.text == "漢字" }))
        first.endComposition()
        first.saveLearning()

        let second = try AzooKeyConverter(memoryDirectory: directory)
        #expect(second.candidates(for: Reading(stem: "かんじ")).first?.text == "漢字")
    }
}
