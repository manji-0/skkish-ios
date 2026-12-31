import Foundation

/// SKK辞書にはなく、利用者が登録した単語。
public struct RegisteredWord: Hashable, Sendable {
    let key: String
    let section: SKKDictionary.Section
    let word: String

    /// 送り仮名が付く語は、付く位置を「〜」で示す。
    public var displayWord: String { section == .okuri ? word + "〜" : word }
    /// 送りあり見出しの末尾の子音は見せない。
    public var displayReading: String { section == .okuri ? key.dropLast() + "〜" : key }
}

/// 確定した候補を見出しごとに新しい順で覚える個人辞書。
///
/// アプリごとに別のキーボードが同じファイルを使うので、メモリの内容で上書きせず、
/// 保存のたびにファイルを読み直して、まだ保存していない変更だけを加える。
public struct SKKUserDictionary {
    private typealias Words = [String: [String]]

    private struct Change {
        let name: String
        let word: String
        let isRemoval: Bool

        func apply(to words: inout Words) {
            let others = (words[name] ?? []).filter { $0 != word }
            let changed = isRemoval ? others : [word] + others
            words[name] = changed.isEmpty ? nil : changed
        }
    }

    private let url: URL
    private var words: Words = [:]
    private var unsaved: [Change] = []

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
        change(Change(name: name, word: word, isRemoval: false))
    }

    mutating func remove(_ word: RegisteredWord) {
        change(Change(name: String(word.section.rawValue) + word.key, word: word.word, isRemoval: true))
    }

    /// 学習した候補も含む、覚えているすべての語。
    var all: [RegisteredWord] {
        words.flatMap { name, words -> [RegisteredWord] in
            guard let section = name.first.flatMap(SKKDictionary.Section.init(rawValue:)) else { return [] }
            return words.map { RegisteredWord(key: String(name.dropFirst()), section: section, word: $0) }
        }
    }

    private mutating func change(_ change: Change) {
        change.apply(to: &words)
        unsaved.append(change)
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
        unsaved.reduce(into: stored) { $1.apply(to: &$0) }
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
    /// SKK辞書にない専門用語とカタカナ語。候補はSKK辞書より後に出す。
    /// 読みをそのままカタカナにした語があれば、カタカナで書くのが普通の読みとみなし、辞書の語より先に出す。
    private let terms: SKKDictionary?
    private var userDictionary: SKKUserDictionary
    private var origins: [Origin?] = []

    public init(dictionary: SKKDictionary?, terms: SKKDictionary? = nil, userDictionary: SKKUserDictionary) {
        self.dictionary = dictionary
        self.terms = terms
        self.userDictionary = userDictionary
    }

    public func candidates(for reading: Reading) -> [ConversionCandidate] {
        var results: [ConversionCandidate] = []
        var seen: Set<String> = []
        origins = []

        func add(_ text: String, annotation: String? = nil, origin: Origin?, isFallback: Bool = false) {
            guard seen.insert(text).inserted else { return }
            results.append(ConversionCandidate(
                id: results.count, text: text, consumed: reading.kana.count, annotation: annotation, isFallback: isFallback
            ))
            origins.append(origin)
        }
        func look(up key: String, in section: SKKDictionary.Section, transform: (String) -> String?) {
            let entries = entries(for: key, in: section)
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

        let katakana = reading.kana.applyingTransform(.hiraganaToKatakana, reverse: false)
        if let okuri = reading.okuri, !okuri.isEmpty {
            look(upStem: reading.stem, okuri: okuri)
        } else {
            let learned = userDictionary.words(for: reading.stem, in: .plain)
            if let katakana, isUsuallyKatakana(reading.stem, katakana) {
                for word in learned + [katakana] {
                    add(word, origin: Origin(key: reading.stem, section: .plain, word: word))
                }
            }
            // 先頭に出さなかったカタカナは、選んだことがなければ最後に回す。
            look(up: reading.stem, in: .plain) { $0 != katakana || learned.contains($0) ? $0 : nil }
            if let (key, numbers) = SKKNumber.template(for: reading.stem) {
                look(up: key, in: .plain) { SKKNumber.fill($0, with: numbers) }
            }
            // 送り仮名の位置が示されていなければ、語幹が長い順にすべての区切りを試す。
            for length in stride(from: reading.stem.count - 1, to: 0, by: -1) {
                look(upStem: String(reading.stem.prefix(length)), okuri: String(reading.stem.dropFirst(length)))
            }
        }
        // ひらがなは改行キーでも確定できるので、カタカナを先にする。
        if let katakana {
            let hasOkuri = reading.okuri?.isEmpty == false
            add(katakana, origin: hasOkuri ? nil : Origin(key: reading.stem, section: .plain, word: katakana), isFallback: true)
        }
        add(reading.kana, origin: nil, isFallback: true)
        return results
    }

    public func hasOkurigana(after stem: String) -> Bool {
        Okurigana.allConsonants.contains { consonant in
            let key = stem + String(consonant)
            return !entries(for: key, in: .okuri).isEmpty || !userDictionary.words(for: key, in: .okuri).isEmpty
        }
    }

    private func isUsuallyKatakana(_ stem: String, _ katakana: String) -> Bool {
        // 「ー」を含む読みでも、「でーたつうしん」のように辞書に語があればそれを優先する。
        let words = entries(for: stem, in: .plain).map(\.word)
        guard words.contains(katakana) || (words.isEmpty && stem.contains("ー")) else { return false }
        // 「くらす」で「暮らす」を選んだことがあれば、「クラス」を割り込ませない。
        return !Okurigana.consonants(for: String(stem.suffix(1))).contains { consonant in
            !userDictionary.words(for: stem.dropLast() + String(consonant), in: .okuri).isEmpty
        }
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

    private func entries(for key: String, in section: SKKDictionary.Section) -> [SKKCandidate] {
        [dictionary, terms].compactMap { $0?.candidates(for: key, in: section) }.flatMap { $0 }
    }

    /// 個人辞書のうち、辞書になく、読みをカタカナにしただけでもない語。読みの順に並べる。
    public var registeredWords: [RegisteredWord] {
        userDictionary.all.filter { word in
            !entries(for: word.key, in: word.section).contains { $0.word == word.word }
                && word.word != word.key.applyingTransform(.hiraganaToKatakana, reverse: false)
        }.sorted { ($0.key, $0.word) < ($1.key, $1.word) }
    }

    public func remove(_ word: RegisteredWord) { userDictionary.remove(word) }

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

    static let allConsonants = Set(rows.flatMap(\.consonants))

    /// 送りあり見出しの末尾に付く子音。「った」のように促音で始まるときは次の文字の子音を使う。
    static func consonants(for okuri: String) -> String {
        guard let first = okuri.first else { return "" }
        guard first == "っ" else { return table[first] ?? "" }
        return okuri.dropFirst().first.flatMap { table[$0] } ?? "t"
    }
}
