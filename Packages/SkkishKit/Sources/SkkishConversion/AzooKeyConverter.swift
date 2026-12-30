import Foundation
import KanaKanjiConverterModuleWithDefaultDictionary
import SkkishCore

/// AzooKeyKanaKanjiConverterを`KanaKanjiConverting`に適合させる。
public final class AzooKeyConverter: KanaKanjiConverting {
    private let converter = KanaKanjiConverter.withDefaultDictionary()
    private let options: ConvertRequestOptions
    private var results: [Candidate] = []

    /// - Parameter memoryDirectory: 変換の学習データを保存する、書き込み可能なディレクトリ。
    public init(memoryDirectory: URL) throws {
        try FileManager.default.createDirectory(at: memoryDirectory, withIntermediateDirectories: true)
        options = ConvertRequestOptions(
            N_best: 10,
            requireJapanesePrediction: true,
            requireEnglishPrediction: false,
            keyboardLanguage: .ja_JP,
            learningType: .inputAndOutput,
            memoryDirectoryURL: memoryDirectory,
            sharedContainerURL: memoryDirectory,
            textReplacer: .withDefaultEmojiDictionary(),
            specialCandidateProviders: nil,
            metadata: .init(versionString: "Skkish")
        )
    }

    public func candidates(for reading: Reading) -> [ConversionCandidate] {
        let kana = reading.kana
        var composing = ComposingText()
        composing.insertAtCursorPosition(kana, inputStyle: .direct)
        results = converter.requestCandidates(composing, options: options).mainResults
        return results.enumerated().map { index, candidate in
            var rest = composing
            rest.prefixComplete(composingCount: candidate.composingCount)
            return ConversionCandidate(
                id: index, text: candidate.text, consumed: kana.count - rest.convertTarget.count
            )
        }
    }

    public func didCommit(_ candidate: ConversionCandidate) {
        let result = results[candidate.id]
        converter.setCompletedData(result)
        converter.updateLearningData(result)
    }

    public func endComposition() {
        converter.stopComposition()
        results = []
    }

    public func saveLearning() {
        converter.commitUpdateLearningData()
    }
}
