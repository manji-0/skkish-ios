import Foundation

/// 「小゛゜」キーによる直前の文字の変形。押すたびに組の中を巡回する。
public enum KanaTransform {
    private static let cycles = [
        "あぁ", "いぃ", "うぅゔ", "えぇ", "おぉ",
        "かが", "きぎ", "くぐ", "けげ", "こご",
        "さざ", "しじ", "すず", "せぜ", "そぞ",
        "ただ", "ちぢ", "つっづ", "てで", "とど",
        "はばぱ", "ひびぴ", "ふぶぷ", "へべぺ", "ほぼぽ",
        "やゃ", "ゆゅ", "よょ", "わゎ",
    ]

    private static let next: [Character: Character] = {
        var table: [Character: Character] = [:]
        for cycle in cycles {
            let characters = Array(cycle)
            for (index, character) in characters.enumerated() {
                table[character] = characters[(index + 1) % characters.count]
            }
        }
        return table
    }()

    /// カタカナは、カタカナのまま変形する。
    public static func next(after character: Character) -> Character? {
        if let hiragana = next[character] { return hiragana }
        let hiragana = String(character).applyingTransform(.hiraganaToKatakana, reverse: true)
        return hiragana?.first.flatMap { next[$0] }.flatMap { String($0).katakana.first }
    }
}

extension String {
    var katakana: String { applyingTransform(.hiraganaToKatakana, reverse: false) ?? self }
}
