extension KeyLayout {
    public init(_ context: LayoutContext) {
        switch context.face {
        case .japanese:
            switch context.settings.japaneseLayout {
            case .kanaFlick: self = .flickPad(Self.kanaKeys(isKatakana: context.isKatakana), context)
            case .onishiRomaji: self = .romaji(Self.onishiLetters, context)
            case .qwertyRomaji: self = .romaji(Self.qwertyLetters, context)
            }
        case .alphabet:
            switch context.settings.alphabetLayout {
            case .onishi: self = .pc(Self.alphabetRows(Self.onishiLetters), trailing: Self.slashKey, context)
            case .qwerty: self = .pc(Self.alphabetRows(Self.qwertyLetters), trailing: Self.slashKey, context)
            case .konishi: self = .flickPad(Self.konishiKeys(isShifted: context.isShifted), context)
            }
        case .number:
            switch context.settings.numberLayout {
            case .dialer: self = .flickPad(Self.dialerKeys, context)
            case .keyboard: self = .pc(Self.numberRows, trailing: Self.cursorKey, context)
            }
        }
    }

    // MARK: - フリック配列

    /// 位置を決める前のキー。
    private typealias FlickKey = (tap: KeyOption, flicks: [FlickDirection: KeyOption], role: Key.Role)

    /// - Parameter characters: 中央3列のキー。左から右、上から下の順。
    private static func flickPad(_ characters: [FlickKey], _ context: LayoutContext) -> KeyLayout {
        var keys = characters.enumerated().map { index, key in
            Key(key.tap, role: key.role, flicks: key.flicks, x: Double(index % 3 + 1), y: Double(index / 3))
        }

        for (y, key) in modeKeys(context).enumerated() {
            keys.append(Key(key.tap, role: key.role, flicks: key.flicks, x: 0, y: Double(y)))
        }

        if context.showsNextKeyboardKey {
            keys.append(Key(cursorLeft, role: .function, x: 0, y: 2, width: 0.5))
            keys.append(Key(cursorRight, role: .function, x: 0.5, y: 2, width: 0.5))
            keys.append(Key(nextKeyboardKey, role: .nextKeyboard, x: 0, y: 3))
        } else {
            keys.append(Key(cursorLeft, role: .function, x: 0, y: 2))
            keys.append(Key(cursorRight, role: .function, x: 0, y: 3))
        }

        keys.append(Key(backspaceKey, role: .backspace, x: 4, y: 0))
        keys.append(Key(spaceKey(context), role: .space, x: 4, y: 1))
        keys.append(Key(enterKey, role: .enter, x: 4, y: 2))
        keys.append(Key(KeyOption("閉じる", .dismissKeyboard), role: .dismissKeyboard, x: 4, y: 3))
        return KeyLayout(form: .flick, columns: 5, rows: 4, keys: keys)
    }

    private static func flick(
        _ tap: KeyOption, left: KeyOption? = nil, up: KeyOption? = nil, right: KeyOption? = nil, down: KeyOption? = nil,
        role: Key.Role = .character
    ) -> FlickKey {
        var flicks: [FlickDirection: KeyOption] = [:]
        flicks[.left] = left
        flicks[.up] = up
        flicks[.right] = right
        flicks[.down] = down
        return (tap, flicks, role)
    }

    /// カナモードでは表示だけを変える。カタカナにするのは`InputEngine`。
    private static func kanaKeys(isKatakana: Bool) -> [FlickKey] {
        func kana(_ text: String) -> KeyOption { KeyOption(isKatakana ? text.katakana : text, .input(.kana(text))) }
        /// 中央・左・上・右・下の順。
        func row(_ text: String) -> FlickKey {
            let options = text.map { kana(String($0)) }
            return flick(options[0], left: options[1], up: options[2], right: options[3], down: options[4])
        }
        return [
            row("あいうえお"), row("かきくけこ"), row("さしすせそ"),
            row("たちつてと"), row("なにぬねの"), row("はひふへほ"),
            row("まみむめも"),
            flick(kana("や"), left: .text("「"), up: kana("ゆ"), right: .text("」"), down: kana("よ")),
            row("らりるれろ"),
            flick(KeyOption("小゛゜", .input(.transformKana))),
            flick(kana("わ"), left: kana("を"), up: kana("ん"), right: kana("ー"), down: .text("〜")),
            flick(.text("、"), left: .text("。"), up: .text("？"), right: .text("！"), down: .text("…")),
        ]
    }

    /// 小西配列（大西拓磨氏考案）。 https://note.com/illlilllililill/n/n368356a8c034
    private static func konishiKeys(isShifted: Bool) -> [FlickKey] {
        func letter(_ character: Character) -> KeyOption {
            .text(isShifted ? character.uppercased() : String(character))
        }
        /// 英単語と後続の空白をまとめて入力する上フリック。
        func word(_ word: String) -> KeyOption {
            .text((isShifted ? word.prefix(1).uppercased() + word.dropFirst() : word) + " ")
        }
        return [
            flick(letter("r")),
            flick(letter("o"), up: word("of"), right: letter("k"), down: letter("u")),
            flick(letter("h"), left: letter("q"), up: word("that"), down: letter("f")),
            flick(letter("n"), up: word("and"), right: letter("g")),
            flick(letter("e"), left: letter("x"), up: letter("c"), right: letter("d"), down: letter("m")),
            flick(letter("t"), left: letter("w"), up: word("the"), right: letter("y"), down: letter("p")),
            flick(letter("i"), up: word("in"), right: letter("z")),
            flick(letter("a"), up: letter("v")),
            flick(letter("s"), left: letter("b"), up: letter("j")),
            flick(KeyOption("⇧", .shift), left: .text("'"), up: .text("\""), right: .text("-"), role: .shift),
            flick(letter("l")),
            flick(.text("."), left: .text(","), up: .text("?"), right: .text("!")),
        ]
    }

    /// 数字は電話のダイアルの並び。記号はフリックで打つ。
    private static let dialerKeys: [FlickKey] = {
        func key(_ options: String) -> FlickKey {
            let options = options.map { KeyOption.text(String($0)) }
            return flick(options[0], left: options[1], up: options[2], right: options[3], down: options.count > 4 ? options[4] : nil)
        }
        return [
            key("1☆♪→"), key("2¥$€"), key("3%°@"),
            key("4○※・"), key("5+×÷"), key("6<=>"),
            key("7「」:"), key("8〒々〆"), key("9^|\\"),
            key("*([)]"), key("0~…_"), key("#,.-/"),
        ]
    }()

    // MARK: - PCキーボードレイアウト

    /// 大西配列（大西拓磨氏考案）。 https://o24.works/layout/
    private static let onishiLetters = ["qlu,.fwryp", "eiao-ktnsh", "zxcv;gdmjb"]
    /// 大西配列と同じ文字を、QWERTY配列の順に並べたもの。「-」はローマ字入力の長音に使うので、打ちやすい中段に置く。
    private static let qwertyLetters = ["qwertyuiop", "asdfghjkl-", "zxcvbnm,.;"]

    /// 英字の3段。
    ///
    /// 下フリックは数字と記号、上フリックは大文字と記号。大文字を上フリックで打つので、シフトキーはない。
    /// 割り当ては大西配列の作者のazooKey用定義 https://o24.works/layout/azookey_en.json に従い、
    /// そこにない「`」「%」「~」「{」「}」だけを空いている場所に足した。
    private static func alphabetRows(_ letters: [String]) -> [[FlickKey]] {
        let up: [Character: String] = [",": "`", ".": "°", "-": "^", ";": "|"]
        return zip(letters, ["1234567890", "'\"()_+!?#@", "<>[]\\*=:&$"]).map { row, down in
            zip(row, down).map { character, down in
                flick(
                    .text(String(character)), left: character == "c" ? .text("{") : nil,
                    up: .text(up[character] ?? character.uppercased()),
                    right: character == "v" ? .text("}") : nil, down: .text(String(down))
                )
            }
        }
    }
    private static let slashKey = flick(.text("/"), up: .text("%"), down: .text("~"))

    /// ローマ字入力の3段。割り当ては大西配列の作者の定義 https://o24.works/layout/azookey_ja.json に従う。
    ///
    /// SKKモードでは、上フリックを大文字の代わりに、その文字からの変換と送り仮名の開始に使う。
    private static func romaji(_ letters: [String], _ context: LayoutContext) -> KeyLayout {
        let symbols: [Character: (tap: KeyOption, up: String)] = [
            ",": (.text("、"), "……"), ".": (.text("。"), "°"),
            "-": (KeyOption("ー", .input(.kana("ー"))), "＾"), ";": (.text("・"), "｜"),
        ]
        let rows = zip(letters, ["1234567890", "'\"（）＿＋！？#@", "＜＞「」＼＊＝：＆¥"]).map { row, down in
            zip(row, down).map { character, down in
                if let symbol = symbols[character] {
                    return flick(symbol.tap, up: .text(symbol.up), down: .text(String(down)))
                }
                return flick(
                    KeyOption(String(character), .input(.romaji(character))),
                    up: context.startsConversion
                        ? KeyOption("▽\(character)", .input(.startConversionWithRomaji(character)))
                        : .text(character.uppercased()),
                    down: .text(String(down))
                )
            }
        }
        return .pc(rows, trailing: cursorKey, context)
    }

    /// 数字と記号のキーボード。ASCIIの記号はすべて、上下のフリックまで含めればこの面で打てる。
    private static let numberRows: [[FlickKey]] = {
        /// 3つの文字列は同じ位置どうしが1つのキーになる。空白は割り当てなし。
        func row(_ taps: String, up: String, down: String) -> [FlickKey] {
            func option(_ character: Character) -> KeyOption? { character == " " ? nil : .text(String(character)) }
            return zip(taps, zip(up, down)).map { tap, flicks in
                flick(.text(String(tap)), up: option(flicks.0), down: option(flicks.1))
            }
        }
        return [
            row("1234567890", up: "          ", down: "☆♪→○・※〒々〆〜"),
            row("-/:;()¥&@\"", up: "~   {}€   ", down: "_\\  []$|  "),
            row(".,?!'+*=%#", up: "       >  ", down: "…   `÷×<°^"),
        ]
    }()

    /// - Parameters:
    ///   - rows: 10キーずつの3段。
    ///   - trailing: 最下段の、空白キーの右隣のキー。
    private static func pc(_ rows: [[FlickKey]], trailing: FlickKey, _ context: LayoutContext) -> KeyLayout {
        var keys = rows.enumerated().flatMap { y, row in
            row.enumerated().map { x, key in
                Key(key.tap, role: key.role, flicks: key.flicks, x: Double(x), y: Double(y))
            }
        }

        typealias Sized = (key: FlickKey, width: Double)
        var leading: [Sized] = modeKeys(context).map { ($0, 1.25) }
        if context.showsNextKeyboardKey { leading.append((flick(nextKeyboardKey, role: .nextKeyboard), 1)) }
        let trailing: [Sized] = [
            (trailing, 1), (flick(backspaceKey, role: .backspace), 1.25), (flick(enterKey, role: .enter), 1.5),
        ]
        let space: FlickKey = flick(spaceKey(context), role: .space)
        let spaceWidth = 10 - (leading + trailing).reduce(0) { $0 + $1.width }
        var x = 0.0
        for (key, width) in leading + [(space, spaceWidth)] + trailing {
            keys.append(Key(key.tap, role: key.role, flicks: key.flicks, x: x, y: 3, width: width))
            x += width
        }
        return KeyLayout(form: .pc, columns: 10, rows: 4, keys: keys)
    }

    // MARK: - 共通のキー

    private static let cursorLeft = KeyOption("◀", .input(.cursor(-1)))
    private static let cursorRight = KeyOption("▶", .input(.cursor(1)))
    private static let cursorKey = flick(
        KeyOption("◀▶", .input(.cursor(-1))), left: cursorLeft, right: cursorRight, role: .function
    )
    private static let backspaceKey = KeyOption("⌫", .input(.backspace))
    private static let enterKey = KeyOption("改行", .input(.enter))
    private static let nextKeyboardKey = KeyOption("🌐", .nextKeyboard)

    private static func spaceKey(_ context: LayoutContext) -> KeyOption {
        KeyOption("空白", .input(.space(context.face == .japanese ? "　" : " ")))
    }

    /// 変換開始とモードの切り替えのキー。英字と数字への切り替えは、どの面でも2つ目に置く。
    private static func modeKeys(_ context: LayoutContext) -> [FlickKey] {
        switch context.face {
        case .japanese where context.startsConversion: [
            flick(KeyOption("▽変換", .input(.startConversion)), role: .startConversion),
            flick(switchKey(.alphabet), up: switchKey(.number), down: katakanaKey(context), role: .function),
        ]
        case .japanese: [
            flick(katakanaKey(context), role: .function),
            flick(switchKey(.alphabet), up: switchKey(.number), role: .function),
        ]
        case .alphabet: [flick(switchKey(.japanese), role: .function), flick(switchKey(.number), role: .function)]
        case .number: [flick(switchKey(.japanese), role: .function), flick(switchKey(.alphabet), role: .function)]
        }
    }

    private static func katakanaKey(_ context: LayoutContext) -> KeyOption {
        KeyOption(context.isKatakana ? "かな" : "カナ", .toggleKatakana)
    }

    private static func switchKey(_ face: Face) -> KeyOption {
        switch face {
        case .japanese: KeyOption("あいう", .switchFace(.japanese))
        case .alphabet: KeyOption("ABC", .switchFace(.alphabet))
        case .number: KeyOption("123", .switchFace(.number))
        }
    }
}
