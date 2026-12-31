import SkkishCore
import Testing

/// どの設定でも、案内するキーがすべて実際の配列にあること。なければ`lessons(for:)`が止まる。
@Test func tutorialFitsEverySetting() {
    for mode in ConversionMode.allCases {
        for japanese in JapaneseLayout.allCases {
            for alphabet in AlphabetLayout.allCases {
                for number in NumberLayout.allCases {
                    let lessons = TutorialLesson.lessons(for: KeyboardSettings(
                        mode: mode, japaneseLayout: japanese, alphabetLayout: alphabet, numberLayout: number
                    ))
                    #expect(lessons.count == (mode == .skk ? 6 : 4))
                }
            }
        }
    }
}

@Test func tutorialShowsWhereToFlick() {
    let lesson = TutorialLesson.lessons(for: KeyboardSettings())[1]
    #expect(lesson.strokes.map(\.key) == ["▽変換", "か", "わ", "さ", "小゛゜", "変換", "確定"])
    #expect(lesson.strokes.map(\.flick) == [nil, nil, .up, .left, nil, nil, nil])
}
