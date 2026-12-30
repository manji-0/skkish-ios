import SwiftUI

struct LicensesView: View {
    private let documents: [(title: String, resource: String)] = [
        ("Mozc", "Mozc-LICENSE"),
        ("Mozcの辞書", "Mozc-dictionary-LICENSE"),
        ("Protocol Buffers", "Protobuf-LICENSE"),
        ("Abseil", "Apache-2.0-LICENSE"),
    ]

    var body: some View {
        List {
            Section("配列") {
                Text("大西配列・小西配列は大西拓磨氏の考案によるものです。")
                Link("大西配列", destination: URL(string: "https://o24.works/layout/")!)
                Link("小西配列", destination: URL(string: "https://note.com/illlilllililill/n/n368356a8c034")!)
            }
            Section("SKK-JISYO.L") {
                Text("Copyright (C) 1988-1995, 1997, 1999-2014 Masahiko Sato, SKK Development Team ほか。GNU General Public License バージョン2以降で配布されています。このアプリには含まれず、利用者が配布元から取得します。")
                Link("配布元", destination: URL(string: "https://github.com/skk-dev/dict")!)
                Link("GNU GPL バージョン2", destination: URL(string: "https://www.gnu.org/licenses/old-licenses/gpl-2.0.html")!)
            }
            Section("専門用語") {
                Text("数学・情報・ビジネスなどの用語は、JMdict（Electronic Dictionary Research and Development Group）、日本語版ウィキペディア、mozcdic-ut-jawikiから抜き出して加工したものです。抜き出した用語の一覧は、クリエイティブ・コモンズ 表示-継承 4.0 国際で利用できます。")
                Link("JMdict", destination: URL(string: "https://www.edrdg.org/jmdict/j_jmdict.html")!)
                Link("ウィキペディア", destination: URL(string: "https://ja.wikipedia.org/")!)
                Link("mozcdic-ut-jawiki", destination: URL(string: "https://github.com/utuhiro78/mozcdic-ut-jawiki")!)
                Link("CC BY-SA 4.0", destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/deed.ja")!)
            }
            ForEach(documents, id: \.resource) { document in
                Section(document.title) {
                    Text(text(of: document.resource)).font(.caption.monospaced())
                }
            }
        }
        .navigationTitle("ライセンス")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func text(of resource: String) -> String {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text
    }
}
