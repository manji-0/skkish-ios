import SkkishCore
import SwiftUI

struct SettingsView: View {
    private static let defaults = KeyboardSettings.sharedDefaults()

    @State private var settings = KeyboardSettings(defaults: defaults)
    @State private var installer = DictionaryInstaller()
    @State private var tryout = ""
    @FocusState private var isTryingOut: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("試し入力") {
                    TextField("ここに入力", text: $tryout, axis: .vertical)
                        .focused($isTryingOut)
                        .accessibilityIdentifier("tryout")
                }
                DictionarySection(installer: installer)
                Section {
                    Picker("日本語モード", selection: $settings.japaneseLayout) {
                        Text("通常フリック").tag(JapaneseLayout.kanaFlick)
                        Text("大西配列キーボード（ローマ字入力）").tag(JapaneseLayout.onishiRomaji)
                    }
                    .labelsHidden()
                } header: {
                    Text("日本語モード")
                }
                Section {
                    Picker("変換の対象", selection: $settings.mode) {
                        Text("変換開始から入力した文字だけ").tag(ConversionMode.skk)
                        Text("入力した文字すべて").tag(ConversionMode.standard)
                    }
                    .labelsHidden()
                } header: {
                    Text("日本語モードの変換の対象")
                } footer: {
                    Text(settings.mode == .skk
                        ? "空白キーが変換開始を兼ねます。空白キーを押した指を離さずに最初の文字のキーまで滑らせると、その文字から変換モードになります。空白キーを押さえたまま別の指で打っても同じです。キーボード上部の候補を選ぶと確定します。読みの途中で同じ操作をすると、そこから送り仮名になります。"
                        : "SKK辞書ではなく、内蔵のかな漢字変換エンジンを使います。空白キーで変換します。")
                }
                Section {
                    Picker("英字モード", selection: $settings.alphabetLayout) {
                        Text("大西配列キーボード").tag(AlphabetLayout.onishi)
                        Text("小西配列フリック").tag(AlphabetLayout.konishi)
                    }
                    .labelsHidden()
                } header: {
                    Text("英字モード")
                } footer: {
                    Text("常に確定入力です。自動補正や単語の候補は出しません。")
                }
                Section {
                    Picker("数字モード", selection: $settings.numberLayout) {
                        Text("ダイアラ").tag(NumberLayout.dialer)
                        Text("専用キーボード").tag(NumberLayout.keyboard)
                    }
                    .labelsHidden()
                } header: {
                    Text("数字モード")
                } footer: {
                    Text("常に確定入力です。")
                }
                Section {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        Link("設定アプリを開く", destination: url)
                    }
                } header: {
                    Text("キーボードを有効にする")
                } footer: {
                    Text("設定 ＞ 一般 ＞ キーボード ＞ キーボード ＞ 新しいキーボードを追加 で「Skkish」を選びます。フルアクセスは不要です。入力するときは地球儀キーで切り替えます。")
                }
                Section {
                    NavigationLink("ライセンス") { LicensesView() }
                }
            }
            .pickerStyle(.inline)
            .navigationTitle("Skkish")
            // キーボードは開くときに設定と辞書を読むので、変えたら閉じて、次に開いたときに反映させる。
            .onChange(of: settings) { _, new in
                new.save(to: Self.defaults)
                isTryingOut = false
            }
            .onChange(of: installer.status) { isTryingOut = false }
        }
    }
}
