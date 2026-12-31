/// 練習で押すキー1つ分。
public struct TutorialStroke: Hashable, Sendable {
    /// キーに見えている文字。
    public let key: String
    public let flick: FlickDirection?
    /// フリックで入る文字。
    public let output: String?
}

/// お手本どおりに打って覚える、1つの課題。
public struct TutorialLesson: Hashable, Sendable {
    public let title: String
    public let instruction: String
    public let strokes: [TutorialStroke]
    public let tip: String?
    /// 始めるときに入力欄に入れておく文字。
    public let initialText: String
    /// 確定した文字がこれと同じになったら、できたとみなす。
    public let goal: String
}

extension TutorialLesson {
    /// 設定に合う課題。日本語モードで始まり、日本語モードで終わる。
    public static func lessons(for settings: KeyboardSettings) -> [TutorialLesson] {
        let keys = StrokeFinder(settings: settings)
        let isRomaji = settings.japaneseLayout == .onishiRomaji
        let isSKK = settings.mode == .skk
        /// 通常変換では、ひらがなのままでも確定の操作がいる。
        let confirm = isSKK ? [] : [keys.enter]

        let conversion: [TutorialLesson] = isSKK ? [
            TutorialLesson(
                title: "ひらがなを打つ", instruction: "普通に打ったひらがなは、そのまま確定します。",
                strokes: isRomaji ? keys.japanese("k", "a", "n", "a") : keys.japanese("か", "な"),
                tip: nil, initialText: "", goal: "かな"
            ),
            TutorialLesson(
                title: "漢字に変換する",
                instruction: isRomaji
                    ? "最初の文字を上にフリックすると、そこから変換の対象になります。入力欄が「漢字」になったら「確定」を押します。"
                    : "「▽変換」を押してから読みを打ちます。入力欄が「漢字」になったら「確定」を押します。",
                strokes: (isRomaji
                    ? keys.japanese("▽k", "a", "n", "j", "i")
                    : keys.japanese("▽変換", "か", "ん", "し", "小゛゜")) + [keys.enter],
                tip: "違う語が出たら「次候補」で選びます。"
                    + (isRomaji ? "「▽変換」キーを押してから打ち始めることもできます。" : "「▽変換」を間違えて押したら、もう一度押すと取り消せます。"),
                initialText: "", goal: "漢字"
            ),
            TutorialLesson(
                title: "送り仮名を付ける",
                instruction: isRomaji
                    ? "送り仮名の最初の文字も上にフリックします。「送り」が自動で選ばれ、続きを打つと確定します。"
                    : "送り仮名の前で、もう一度同じキーを押します。「送り」が自動で選ばれ、続きを打つと確定します。",
                strokes: isRomaji
                    ? keys.japanese("▽o", "k", "u", "▽r", "i", "m", "a", "s", "u")
                    : keys.japanese("▽変換", "お", "く") + [keys.okurigana] + keys.japanese("り", "ま", "す"),
                tip: "違う語が選ばれたら、空白キーで次の候補に移ります。確定したあとでも、候補行の左の「↩\u{FE0E}」で選び直せます。",
                initialText: "", goal: "送ります"
            ),
        ] : [
            TutorialLesson(
                title: "漢字に変換する",
                instruction: "読みを打つと、入力欄に先頭の候補が出ます。「漢字」になるまで「次候補」を押し、「確定」で決めます。",
                strokes: (isRomaji ? keys.japanese("k", "a", "n", "j", "i") : keys.japanese("か", "ん", "し", "小゛゜"))
                    + [keys.nextCandidate, keys.enter],
                tip: "候補を直接押しても確定します。違う語で確定したら、候補行の左の「↩\u{FE0E}」で選び直せます。",
                initialText: "", goal: "漢字"
            ),
        ]

        return conversion + [
            TutorialLesson(
                title: "カタカナを打つ", instruction: "カナモードの間は、打った文字がカタカナで確定します。同じ操作で元に戻ります。",
                strokes: keys.japanese("カナ") + (isRomaji ? keys.japanese("k", "a", "n", "a") : keys.katakana("カ", "ナ"))
                    + keys.katakana("かな") + (isRomaji ? keys.japanese("d", "a") : keys.japanese("た", "小゛゜")) + confirm,
                tip: nil, initialText: "", goal: "カナだ"
            ),
            TutorialLesson(
                title: "カーソルを動かす", instruction: "空白キーを左に少し滑らせて、「か」と「た」の間に「な」を入れます。",
                strokes: [TutorialStroke(key: "空白", flick: .left, output: "滑らせる")]
                    + (isRomaji ? keys.japanese("n", "a") : keys.japanese("な")) + confirm,
                tip: "動きすぎたら、指を離さずに右へ戻します。", initialText: "かた", goal: "かなた"
            ),
            TutorialLesson(
                title: "英字と数字を打つ", instruction: "左側のキーでモードを切り替えます。英字と数字は、いつもそのまま確定します。",
                strokes: keys.japanese("ABC") + keys.alphabet("h", "i", "123") + keys.number("1", "あいう")
                    + (isRomaji ? keys.japanese("k", "a") : keys.japanese("か")) + confirm,
                tip: settings.alphabetLayout == .onishi
                    ? "大文字は、英字モードで文字を上にフリックします。" : "大文字は、英字モードで「⇧」を押してから打ちます。",
                initialText: "", goal: "hi1か"
            ),
        ]
    }
}

/// 打ちたい文字が、どのキーのどの向きにあるかを実際の配列から探す。
private struct StrokeFinder {
    let settings: KeyboardSettings

    let enter = TutorialStroke(key: "確定", flick: nil, output: nil)
    let nextCandidate = TutorialStroke(key: "次候補", flick: nil, output: nil)
    let okurigana = TutorialStroke(key: "▽送り", flick: nil, output: nil)

    func japanese(_ labels: String...) -> [TutorialStroke] { find(labels, .japanese) }
    func katakana(_ labels: String...) -> [TutorialStroke] { find(labels, .japanese, isKatakana: true) }
    func alphabet(_ labels: String...) -> [TutorialStroke] { find(labels, .alphabet) }
    func number(_ labels: String...) -> [TutorialStroke] { find(labels, .number) }

    private func find(_ labels: [String], _ face: Face, isKatakana: Bool = false) -> [TutorialStroke] {
        let keys = KeyLayout(LayoutContext(
            settings: settings, face: face, isShifted: false, isKatakana: isKatakana, showsNextKeyboardKey: false
        )).keys
        return labels.map { label in
            if keys.contains(where: { $0.tap.label == label }) {
                return TutorialStroke(key: label, flick: nil, output: nil)
            }
            for key in keys {
                for (direction, option) in key.flicks where option.label == label {
                    return TutorialStroke(key: key.tap.label, flick: direction, output: label)
                }
            }
            preconditionFailure("配列にないキー: \(label)")
        }
    }
}
