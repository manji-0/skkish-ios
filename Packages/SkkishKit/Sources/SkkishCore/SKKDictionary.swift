import Foundation

public struct SKKCandidate: Equatable, Sendable {
    /// 数値変換の「#1」などを含むことがある、辞書に書かれたままの語。
    public let word: String
    public let annotation: String?

    public init(word: String, annotation: String? = nil) {
        self.word = word
        self.annotation = annotation
    }
}

public enum SKKDictionaryError: Error {
    case unreadableEncoding
    case missingEntries
    case notCompiled
}

/// SKK-JISYO形式の辞書を、キーボード拡張の少ないメモリで引けるようにしたもの。
///
/// 元の辞書はEUC-JPで並び順も一定しないため、あらかじめ`compile`で
/// 「種別＋見出し␣/候補/…/」の行をUTF-8のバイト順に並べたファイルにしておく。
/// 引くときはファイルをメモリに写像し、二分探索で必要な行だけを読む。
public struct SKKDictionary: Sendable {
    public enum Section: Character, Sendable {
        /// 送りあり。見出しは「おくr」のように送り仮名の子音で終わる。
        case okuri = "a"
        /// 送りなし。
        case plain = "n"
    }

    private static let header = "!skkish-dictionary-1\n"

    private let data: Data

    public init(contentsOf url: URL) throws {
        try self.init(compiled: Data(contentsOf: url, options: .alwaysMapped))
    }

    public init(compiled data: Data) throws {
        guard data.starts(with: Self.header.utf8) else { throw SKKDictionaryError.notCompiled }
        self.data = data
    }

    public static func compile(_ source: Data) throws -> Data {
        let firstLine = String(decoding: source.prefix(200), as: UTF8.self).prefix { $0 != "\n" }.lowercased()
        let encodings: [String.Encoding] = firstLine.contains("utf-8") ? [.utf8] : [.japaneseEUC, .utf8]
        guard let text = encodings.lazy.compactMap({ String(data: source, encoding: $0) }).first else {
            throw SKKDictionaryError.unreadableEncoding
        }
        var section: Section?
        var entries: [Section: [String]] = [.okuri: [], .plain: []]
        text.enumerateLines { line, _ in
            if line.hasPrefix(";; okuri-ari entries") {
                section = .okuri
            } else if line.hasPrefix(";; okuri-nasi entries") {
                section = .plain
            } else if let section, !line.hasPrefix(";"), line.contains(" /") {
                entries[section]?.append(String(section.rawValue) + line)
            }
        }
        guard let okuri = entries[.okuri], let plain = entries[.plain], !okuri.isEmpty, !plain.isEmpty else {
            throw SKKDictionaryError.missingEntries
        }
        // Swiftの文字列比較はUnicode正準順序なので、探索と同じバイト順で並べる。
        let lines = (okuri + plain).map { Array($0.utf8) }.sorted { $0.lexicographicallyPrecedes($1) }
        var output = Data(header.utf8)
        for line in lines {
            output.append(contentsOf: line)
            output.append(UInt8(ascii: "\n"))
        }
        return output
    }

    public func candidates(for key: String, in section: Section) -> [SKKCandidate] {
        let target = Array((String(section.rawValue) + key + " ").utf8)
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var low = Self.header.utf8.count
            var high = bytes.count
            while low < high {
                var start = low + (high - low) / 2
                while start > low, bytes[start - 1] != UInt8(ascii: "\n") { start -= 1 }
                let end = bytes[start..<high].firstIndex(of: UInt8(ascii: "\n")) ?? high
                let line = bytes[start..<end]
                if line.starts(with: target) {
                    return Self.parse(String(decoding: line.dropFirst(target.count), as: UTF8.self))
                }
                if line.lexicographicallyPrecedes(target) { low = min(end + 1, high) } else { high = start }
            }
            return []
        }
    }

    // MARK: - 候補の書式

    static func parse(_ body: String) -> [SKKCandidate] {
        var candidates: [SKKCandidate] = []
        var isInOkuriBlock = false
        for field in body.split(separator: "/") {
            // 「[り/送/]」は送り仮名ごとの優先候補で、同じ語が外側にもある。
            if field.hasPrefix("[") { isInOkuriBlock = true; continue }
            if isInOkuriBlock { isInOkuriBlock = field != "]"; continue }
            let parts = field.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
            guard let word = decode(String(parts[0])), !word.isEmpty else { continue }
            let annotation = parts.count > 1 ? decode(String(parts[1])) : nil
            candidates.append(SKKCandidate(word: word, annotation: annotation?.isEmpty == false ? annotation : nil))
        }
        return candidates
    }

    /// 区切り文字を含む語は`(concat "and\057or")`と書かれている。ほかのLisp式は評価できないので捨てる。
    private static func decode(_ field: String) -> String? {
        guard field.hasPrefix("("), field.hasSuffix(")"), field.contains("\"") else {
            return isLispCall(field) ? nil : field
        }
        guard field.hasPrefix("(concat ") else { return nil }
        var output = ""
        var isInString = false
        var characters = Array(field.dropFirst("(concat ".count).dropLast())[...]
        while let character = characters.popFirst() {
            if character == "\"" {
                isInString.toggle()
            } else if isInString, character == "\\" {
                let octal = characters.prefix(3)
                if octal.count == 3, let code = UInt8(String(octal), radix: 8) {
                    output.unicodeScalars.append(Unicode.Scalar(code))
                    characters = characters.dropFirst(3)
                } else if let escaped = characters.popFirst() {
                    output.append(escaped)
                }
            } else if isInString {
                output.append(character)
            }
        }
        return output
    }

    /// 「(株)」のような普通の語と、「(skk-current-date)」のような式を区別する。
    private static func isLispCall(_ field: String) -> Bool {
        guard field.hasPrefix("("), field.hasSuffix(")"), let first = field.dropFirst().first else { return false }
        return first.isASCII && first.isLetter && field.contains("-")
    }
}
