import Foundation
import MozcEngine
import SkkishCore

/// Mozcを`KanaKanjiConverting`に適合させる。
///
/// Mozcは学習の保存先をプロセスで1つしか持てないので、保存先の違うものを同時に使わないこと。
public final class MozcConverter: KanaKanjiConverting {
    public enum Failure: Error { case cannotStart, cannotSave }

    private static let maximumCandidates: Int32 = 60
    /// 変換の時間は読みの長さに比例して延びるので、これより後ろは、前を確定してから変換する。
    static let maximumReadingLength = 100
    private let engine: OpaquePointer
    /// `engine`がいま候補を持っている読みと、その候補。
    private var latest: (kana: String, candidates: [ConversionCandidate])?

    /// - Parameter profileDirectory: 変換の学習データを保存する、書き込み可能なディレクトリ。
    public init(profileDirectory: URL) throws {
        try FileManager.default.createDirectory(at: profileDirectory, withIntermediateDirectories: true)
        guard let data = Bundle.module.url(forResource: "mozc", withExtension: "data"),
              let engine = mozc_engine_create(data.path(percentEncoded: false), profileDirectory.path(percentEncoded: false))
        else { throw Failure.cannotStart }
        self.engine = engine
    }

    deinit { mozc_engine_destroy(engine) }

    public func candidates(for reading: Reading) -> [ConversionCandidate] {
        let kana = String(reading.kana.prefix(Self.maximumReadingLength))
        if let latest, latest.kana == kana { return latest.candidates }
        let candidates = convert(kana)
        latest = (kana, candidates)
        return candidates
    }

    private func convert(_ kana: String) -> [ConversionCandidate] {
        let count = mozc_engine_convert(engine, kana, Self.maximumCandidates)
        var seen: Set<String> = []
        let candidates = (0..<count).compactMap { index -> ConversionCandidate? in
            let text = String(cString: mozc_engine_candidate(engine, index))
            let consumed = Int(mozc_engine_candidate_consumed(engine, index))
            // 学習した候補は、元の候補と重ねて返ってくる。
            guard seen.insert("\(consumed) \(text)").inserted else { return nil }
            return ConversionCandidate(id: Int(index), text: text, consumed: consumed)
        }
        // 「々」のように候補のない読みも、そのまま確定できるようにする。番号は`engine`の候補を指さない。
        if candidates.isEmpty { return [ConversionCandidate(id: -1, text: kana, consumed: kana.count)] }
        return candidates.preferringArabicNumerals()
    }

    public func didCommit(_ candidate: ConversionCandidate) {
        // 失敗しても学習されないだけで、確定した文字には影響しない。
        _ = mozc_engine_commit(engine, Int32(candidate.id))
        latest = nil
    }

    public func endComposition() {
        mozc_engine_reset(engine)
        latest = nil
    }

    public func saveLearning() throws {
        guard mozc_engine_sync(engine) else { throw Failure.cannotSave }
    }
}

extension [ConversionCandidate] {
    /// 「三十分」より「30分」を先に並べる。「一人」や「十分」のように、漢数字が1字だけの語は変えない。
    func preferringArabicNumerals() -> Self {
        var result = self
        for candidate in self where candidate.text.contains(/[0-9]/) {
            guard let from = result.firstIndex(of: candidate),
                  let to = result[..<from].firstIndex(where: {
                      $0.consumed == candidate.consumed && $0.text.contains(/[〇一二三四五六七八九十百千万億]{2}/)
                          && $0.text.maskingNumbers == candidate.text.maskingNumbers
                  })
            else { continue }
            result.insert(result.remove(at: from), at: to)
        }
        return result
    }
}

private extension String {
    var maskingNumbers: String { replacing(/[0-9〇一二三四五六七八九十百千万億]+/, with: "#") }
}
