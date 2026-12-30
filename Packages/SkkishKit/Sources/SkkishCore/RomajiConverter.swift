/// ローマ字を1打鍵ずつ受け取り、かなが決まった分だけ返す。
public struct RomajiConverter: Sendable {
    public private(set) var pending = ""

    public init() {}

    public mutating func input(_ character: Character) -> String {
        pending.append(contentsOf: character.lowercased())
        var output = ""
        while !pending.isEmpty {
            if let kana = Self.table[pending] {
                output += kana
                pending = ""
            } else if Self.prefixes.contains(pending) {
                break
            } else {
                let first = pending.removeFirst()
                if first == "n" {
                    output += "ん"
                } else if first == pending.first, first.isLetter {
                    output += "っ"
                } else if first == "t", pending.hasPrefix("c") {
                    output += "っ"
                } else if pending.isEmpty {
                    output.append(first)
                }
            }
        }
        return output
    }

    /// 入力の区切り。末尾の「n」は「ん」にし、それ以外の未完成の子音は捨てる。
    public mutating func finish() -> String {
        defer { pending = "" }
        return pending == "n" ? "ん" : ""
    }

    public mutating func deleteLast() { _ = pending.popLast() }

    private static let table: [String: String] = {
        var table = ["nn": "ん", "xtu": "っ", "ltu": "っ", "xtsu": "っ", "ltsu": "っ", "xwa": "ゎ", "lwa": "ゎ"]
        func add(_ consonants: String..., kana: [String]) {
            for consonant in consonants {
                for (vowel, kana) in zip(["a", "i", "u", "e", "o"], kana) where !kana.isEmpty {
                    table[consonant + vowel] = kana
                }
            }
        }
        func row(_ text: String) -> [String] { text.map { $0 == "＿" ? "" : String($0) } }
        func small(_ base: String, _ vowels: String) -> [String] {
            vowels.map { $0 == "＿" ? "" : $0 == "・" ? base : base + String($0) }
        }
        add("", kana: row("あいうえお"))
        add("k", kana: row("かきくけこ"))
        add("c", kana: row("かしくせこ"))
        add("s", kana: row("さしすせそ"))
        add("t", kana: row("たちつてと"))
        add("n", kana: row("なにぬねの"))
        add("h", kana: row("はひふへほ"))
        add("m", kana: row("まみむめも"))
        add("y", kana: row("や＿ゆ＿よ"))
        add("r", kana: row("らりるれろ"))
        add("g", kana: row("がぎぐげご"))
        add("z", kana: row("ざじずぜぞ"))
        add("d", kana: row("だぢづでど"))
        add("b", kana: row("ばびぶべぼ"))
        add("p", kana: row("ぱぴぷぺぽ"))
        add("x", "l", kana: row("ぁぃぅぇぉ"))
        add("xy", "ly", kana: row("ゃ＿ゅ＿ょ"))
        add("w", kana: ["わ", "うぃ", "う", "うぇ", "を"])
        add("f", kana: small("ふ", "ぁぃ・ぇぉ"))
        add("v", kana: small("ゔ", "ぁぃ・ぇぉ"))
        add("q", kana: small("く", "ぁぃ・ぇぉ"))
        add("j", kana: small("じ", "ゃ・ゅぇょ"))
        for (consonant, base) in [
            ("ky", "き"), ("gy", "ぎ"), ("sy", "し"), ("zy", "じ"), ("jy", "じ"), ("ty", "ち"), ("cy", "ち"),
            ("dy", "ぢ"), ("ny", "に"), ("hy", "ひ"), ("by", "び"), ("py", "ぴ"), ("my", "み"), ("ry", "り"), ("fy", "ふ"),
        ] {
            add(consonant, kana: small(base, "ゃぃゅぇょ"))
        }
        add("sh", kana: small("し", "ゃ・ゅぇょ"))
        add("ch", kana: small("ち", "ゃ・ゅぇょ"))
        add("ts", kana: small("つ", "ぁぃ・ぇぉ"))
        add("th", kana: small("て", "ゃぃゅぇょ"))
        add("dh", kana: small("で", "ゃぃゅぇょ"))
        add("tw", kana: small("と", "ぁぃぅぇぉ"))
        add("dw", kana: small("ど", "ぁぃぅぇぉ"))
        return table
    }()

    private static let prefixes: Set<String> = Set(table.keys.flatMap { key in
        (1..<key.count).map { String(key.prefix($0)) }
    })
}
