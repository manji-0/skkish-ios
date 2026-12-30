import Foundation

/// 確定した候補を見出しごとに新しい順で覚える個人辞書。
///
/// アプリごとに別のキーボードが同じファイルを使うので、メモリの内容で上書きせず、
/// 保存のたびにファイルを読み直して、まだ保存していない分だけを加える。
public struct SKKUserDictionary {
    private typealias Words = [String: [String]]

    private let url: URL
    private var words: Words = [:]
    private var unsaved: [(name: String, word: String)] = []

    public init(url: URL) {
        self.url = url
        reload()
    }

    func words(for key: String, in section: SKKDictionary.Section) -> [String] {
        words[String(section.rawValue) + key] ?? []
    }

    mutating func learn(_ word: String, for key: String, in section: SKKDictionary.Section) {
        let name = String(section.rawValue) + key
        guard words[name]?.first != word else { return }
        Self.add(word, to: name, in: &words)
        unsaved.append((name, word))
    }

    /// ほかのキーボードが保存した内容を取り込む。読めなければいまの内容を使い続ける。
    mutating func reload() {
        if let stored = try? Self.read(url) { words = merged(into: stored) }
    }

    mutating func save() throws {
        guard !unsaved.isEmpty else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordinationError: NSError?
        var result: Result<Words, any Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { url in
            result = Result {
                let latest = merged(into: try Self.readMovingBrokenFile(url))
                try JSONEncoder().encode(latest).write(to: url, options: .atomic)
                return latest
            }
        }
        if let coordinationError { throw coordinationError }
        if let result { words = try result.get() }
        unsaved = []
    }

    private func merged(into stored: Words) -> Words {
        unsaved.reduce(into: stored) { Self.add($1.word, to: $1.name, in: &$0) }
    }

    private static func add(_ word: String, to name: String, in words: inout Words) {
        words[name] = [word] + (words[name] ?? []).filter { $0 != word }
    }

    private static func read(_ url: URL) throws -> Words {
        do {
            return try JSONDecoder().decode(Words.self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return [:]
        }
    }

    /// 壊れたファイルは上書きせずに脇へよけ、空の辞書から始める。
    private static func readMovingBrokenFile(_ url: URL) throws -> Words {
        do {
            return try read(url)
        } catch is DecodingError {
            let name = "\(url.lastPathComponent).broken-\(UUID().uuidString)"
            try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appending(path: name))
            return [:]
        }
    }
}

/// SKK辞書による変換。文節には分けず、読みの全体を1語として引く。
public final class SKKConverter: KanaKanjiConverting {
    private struct Origin {
        let key: String
        let section: SKKDictionary.Section
        let word: String
    }

    /// 辞書をまだ用意していなければ`nil`。その間もかな・カタカナへの変換はできる。
    public var dictionary: SKKDictionary?
    private var userDictionary: SKKUserDictionary
    private var origins: [Origin?] = []

    public init(dictionary: SKKDictionary?, userDictionary: SKKUserDictionary) {
        self.dictionary = dictionary
        self.userDictionary = userDictionary
    }

    public func candidates(for reading: Reading) -> [ConversionCandidate] {
        var results: [ConversionCandidate] = []
        var seen: Set<String> = []
        origins = []

        func add(_ text: String, annotation: String? = nil, origin: Origin?) {
            guard seen.insert(text).inserted else { return }
            results.append(ConversionCandidate(
                id: results.count, text: text, consumed: reading.kana.count, annotation: annotation
            ))
            origins.append(origin)
        }
        func look(up key: String, in section: SKKDictionary.Section, transform: (String) -> String?) {
            let entries = dictionary?.candidates(for: key, in: section) ?? []
            let learned = userDictionary.words(for: key, in: section)
            let recent = learned.map { word in entries.first { $0.word == word } ?? SKKCandidate(word: word) }
            for entry in recent + entries {
                guard let text = transform(entry.word) else { continue }
                add(text, annotation: entry.annotation, origin: Origin(key: key, section: section, word: entry.word))
            }
        }
        func look(upStem stem: String, okuri: String) {
            for consonant in Okurigana.consonants(for: okuri) {
                look(up: stem + String(consonant), in: .okuri) { $0 + okuri }
            }
        }

        if let okuri = reading.okuri, !okuri.isEmpty {
            look(upStem: reading.stem, okuri: okuri)
        } else {
            look(up: reading.stem, in: .plain) { $0 }
            if let (key, numbers) = SKKNumber.template(for: reading.stem) {
                look(up: key, in: .plain) { SKKNumber.fill($0, with: numbers) }
            }
            // 送り仮名の位置が示されていなければ、語幹が長い順にすべての区切りを試す。
            for length in stride(from: reading.stem.count - 1, to: 0, by: -1) {
                look(upStem: String(reading.stem.prefix(length)), okuri: String(reading.stem.dropFirst(length)))
            }
        }
        add(reading.kana, origin: nil)
        if let katakana = reading.kana.applyingTransform(.hiraganaToKatakana, reverse: false) {
            add(katakana, origin: nil)
        }
        return results
    }

    public func didCommit(_ candidate: ConversionCandidate) {
        guard let origin = origins[candidate.id] else { return }
        userDictionary.learn(origin.word, for: origin.key, in: origin.section)
    }

    public func canRegisterWord(for reading: Reading) -> Bool {
        !reading.stem.isEmpty && entry(for: reading) != nil
    }

    public func register(_ word: String, for reading: Reading) {
        guard let (key, section) = entry(for: reading) else { return }
        userDictionary.learn(word, for: key, in: section)
    }

    private func entry(for reading: Reading) -> (key: String, section: SKKDictionary.Section)? {
        guard let okuri = reading.okuri, !okuri.isEmpty else { return (reading.stem, .plain) }
        return Okurigana.consonants(for: okuri).first.map { (reading.stem + String($0), .okuri) }
    }

    public func endComposition() { origins = [] }

    public func saveLearning() throws { try userDictionary.save() }

    public func reloadUserDictionary() { userDictionary.reload() }
}

enum Okurigana {
    private static let rows: [(kana: String, consonants: String)] = [
        ("あ", "a"), ("い", "i"), ("う", "u"), ("え", "e"), ("お", "o"),
        ("かきくけこ", "k"), ("がぎぐげご", "g"), ("さしすせそ", "s"), ("ざずぜぞ", "z"), ("じ", "jz"),
        ("たつてと", "t"), ("ち", "ct"), ("だぢづでど", "d"), ("なにぬねのん", "n"), ("はひへほ", "h"), ("ふ", "hf"),
        ("ばびぶべぼ", "b"), ("ぱぴぷぺぽ", "p"), ("まみむめも", "m"), ("やゆよ", "y"), ("らりるれろ", "r"), ("わを", "w"),
    ]

    private static let table: [Character: String] = Dictionary(
        uniqueKeysWithValues: rows.flatMap { row in row.kana.map { ($0, row.consonants) } }
    )

    /// 送りあり見出しの末尾に付く子音。「った」のように促音で始まるときは次の文字の子音を使う。
    static func consonants(for okuri: String) -> String {
        guard let first = okuri.first else { return "" }
        guard first == "っ" else { return table[first] ?? "" }
        return okuri.dropFirst().first.flatMap { table[$0] } ?? "t"
    }
}
