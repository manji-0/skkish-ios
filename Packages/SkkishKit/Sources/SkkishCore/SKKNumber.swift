import Foundation

/// 見出しの数値を「#」に置き換えて引き、候補の「#1」などを実際の数値で埋める。
enum SKKNumber {
    /// 「だい5」を「だい#」と「5」に分ける。数値がなければ`nil`。
    static func template(for reading: String) -> (key: String, numbers: [String])? {
        var key = ""
        var numbers: [String] = []
        var digits = ""
        func close() {
            guard !digits.isEmpty else { return }
            key.append("#")
            numbers.append(digits)
            digits = ""
        }
        for character in reading {
            if character.isASCII, character.isNumber {
                digits.append(character)
            } else {
                close()
                key.append(character)
            }
        }
        close()
        return numbers.isEmpty ? nil : (key, numbers)
    }

    /// 対応しない形式を含む候補は`nil`にする。
    static func fill(_ word: String, with numbers: [String]) -> String? {
        var output = ""
        var remaining = numbers[...]
        var characters = Array(word)[...]
        while let character = characters.popFirst() {
            guard character == "#", let type = characters.first, type.isASCII, type.isNumber else {
                output.append(character)
                continue
            }
            characters.removeFirst()
            guard let number = remaining.popFirst(), let text = format(number, type: type) else { return nil }
            output += text
        }
        return output
    }

    private static func format(_ number: String, type: Character) -> String? {
        switch type {
        case "0": number
        case "1": number.applyingTransform(.fullwidthToHalfwidth, reverse: true)
        case "2": replaceDigits(number, with: "〇一二三四五六七八九")
        case "3": positional(number, digits: "〇一二三四五六七八九", units: ["", "十", "百", "千"], omitsOne: true, large: ["", "万", "億", "兆", "京"])
        case "5": positional(number, digits: "零壱弐参四五六七八九", units: ["", "拾", "百", "千"], omitsOne: false, large: ["", "萬", "億", "兆", "京"])
        case "8": grouped(number)
        // 将棋の棋譜。「34」を「３四」にする。
        case "9": number.count == 2
            ? number.prefix(1).applyingTransform(.fullwidthToHalfwidth, reverse: true)! + replaceDigits(String(number.suffix(1)), with: "〇一二三四五六七八九")
            : nil
        default: nil
        }
    }

    private static func replaceDigits(_ number: String, with table: String) -> String {
        let table = Array(table)
        return String(number.map { table[$0.wholeNumberValue!] })
    }

    private static func positional(_ number: String, digits: String, units: [String], omitsOne: Bool, large: [String]) -> String? {
        let digits = Array(digits)
        let values = Array(number.drop { $0 == "0" }.reversed()).map { $0.wholeNumberValue! }
        guard !values.isEmpty else { return String(digits[0]) }
        guard values.count <= large.count * 4 else { return nil }
        var output = ""
        for start in stride(from: 0, to: values.count, by: 4) {
            var group = ""
            for (place, value) in values[start..<min(start + 4, values.count)].enumerated() where value != 0 {
                let digit = value == 1 && place > 0 && omitsOne ? "" : String(digits[value])
                group = digit + units[place] + group
            }
            if !group.isEmpty { output = group + large[start / 4] + output }
        }
        return output
    }

    private static func grouped(_ number: String) -> String {
        var output = ""
        for (offset, digit) in number.reversed().enumerated() {
            if offset > 0, offset % 3 == 0 { output = "," + output }
            output = String(digit) + output
        }
        return output
    }
}
