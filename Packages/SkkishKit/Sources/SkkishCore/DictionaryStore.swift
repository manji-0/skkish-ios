import Foundation

/// アプリが書き込み、キーボード拡張が読む辞書の置き場所。
public struct DictionaryStore: Sendable {
    public let url: URL

    public init(directory: URL) {
        url = directory.appending(path: "SKK-JISYO.L.compiled")
    }

    /// App Groupの共有領域。App Groupが設定されていなければ`nil`。
    public static func shared(bundle: Bundle = .main) -> DictionaryStore? {
        guard let group = bundle.object(forInfoDictionaryKey: "SkkishAppGroup") as? String,
              let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return nil }
        return DictionaryStore(directory: directory)
    }

    public var installedDate: Date? {
        try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }

    /// SKK-JISYO形式のデータを検証・変換して保存する。失敗したときは以前の辞書が残る。
    public func install(_ source: Data) throws {
        try SKKDictionary.compile(source).write(to: url, options: .atomic)
    }

    public func load() throws -> SKKDictionary { try SKKDictionary(contentsOf: url) }
}
