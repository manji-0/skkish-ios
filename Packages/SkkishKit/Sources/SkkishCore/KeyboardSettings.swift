import Foundation

public enum ConversionMode: String, CaseIterable, Sendable {
    /// 変換開始の操作をしてから入力したひらがなだけを変換対象にする。
    case skk
    /// 入力したひらがなをすべて変換対象にする。
    case standard
}

public enum JapaneseLayout: String, CaseIterable, Sendable {
    case kanaFlick
    /// 大西配列（PCキーボードレイアウト）でローマ字かな入力をする。
    case onishiRomaji
    /// QWERTY配列でローマ字かな入力をする。
    case qwertyRomaji
}

public enum AlphabetLayout: String, CaseIterable, Sendable {
    /// 大西配列（PCキーボードレイアウト）
    case onishi
    /// QWERTY配列（PCキーボードレイアウト）
    case qwerty
    /// 小西配列（フリック）
    case konishi
}

public enum NumberLayout: String, CaseIterable, Sendable {
    /// 電話のダイアルと同じ並び。
    case dialer
    /// 数字の段と記号の段を持つPCキーボードレイアウト。
    case keyboard
}

public struct KeyboardSettings: Equatable, Sendable {
    public var mode: ConversionMode
    public var japaneseLayout: JapaneseLayout
    public var alphabetLayout: AlphabetLayout
    public var numberLayout: NumberLayout

    public init(
        mode: ConversionMode = .skk,
        japaneseLayout: JapaneseLayout = .kanaFlick,
        alphabetLayout: AlphabetLayout = .onishi,
        numberLayout: NumberLayout = .dialer
    ) {
        self.mode = mode
        self.japaneseLayout = japaneseLayout
        self.alphabetLayout = alphabetLayout
        self.numberLayout = numberLayout
    }

    private enum Name {
        static let mode = "conversionMode"
        static let japaneseLayout = "japaneseLayout"
        static let alphabetLayout = "alphabetLayout"
        static let numberLayout = "numberLayout"
    }

    /// 未設定の値や知らない値は規定値として読む。
    public init(defaults: UserDefaults) {
        func read<Value: RawRepresentable>(_ name: String, _ fallback: Value) -> Value where Value.RawValue == String {
            defaults.string(forKey: name).flatMap(Value.init(rawValue:)) ?? fallback
        }
        let fallback = KeyboardSettings()
        self.init(
            mode: read(Name.mode, fallback.mode),
            japaneseLayout: read(Name.japaneseLayout, fallback.japaneseLayout),
            alphabetLayout: read(Name.alphabetLayout, fallback.alphabetLayout),
            numberLayout: read(Name.numberLayout, fallback.numberLayout)
        )
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(mode.rawValue, forKey: Name.mode)
        defaults.set(japaneseLayout.rawValue, forKey: Name.japaneseLayout)
        defaults.set(alphabetLayout.rawValue, forKey: Name.alphabetLayout)
        defaults.set(numberLayout.rawValue, forKey: Name.numberLayout)
    }

    /// アプリとキーボード拡張が共有する設定領域。App Group名はInfo.plistから得る。
    public static func sharedDefaults(bundle: Bundle = .main) -> UserDefaults {
        guard let group = bundle.object(forInfoDictionaryKey: "SkkishAppGroup") as? String,
              let defaults = UserDefaults(suiteName: group) else { return .standard }
        return defaults
    }
}
