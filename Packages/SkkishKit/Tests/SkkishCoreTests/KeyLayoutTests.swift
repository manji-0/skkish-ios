import Foundation
import Testing
@testable import SkkishCore

@Suite struct KeyLayoutTests {
    private static let contexts: [LayoutContext] = {
        var contexts: [LayoutContext] = []
        for mode in ConversionMode.allCases {
            for japanese in JapaneseLayout.allCases {
                for alphabet in AlphabetLayout.allCases {
                    for number in NumberLayout.allCases {
                        for face in Face.allCases {
                            for flag in [false, true] {
                                contexts.append(LayoutContext(
                                    settings: .init(
                                        mode: mode, japaneseLayout: japanese, alphabetLayout: alphabet, numberLayout: number
                                    ),
                                    face: face, showsNextKeyboardKey: flag
                                ))
                            }
                        }
                    }
                }
            }
        }
        return contexts
    }()

    private func options(_ layout: KeyLayout) -> [KeyOption] {
        layout.keys.flatMap { [$0.tap] + Array($0.flicks.values) }
    }

    @Test func everyLayoutTilesItsGridExactly() {
        for context in Self.contexts {
            let layout = KeyLayout(context)
            let area = layout.keys.reduce(0) { $0 + $1.width * $1.height }
            #expect(abs(area - layout.columns * layout.rows) < 0.001, "\(context)")
            for key in layout.keys {
                #expect(key.x >= 0 && key.x + key.width <= layout.columns + 0.001)
                #expect(key.y >= 0 && key.y + key.height <= layout.rows + 0.001)
                // フリック面の1列は、PC配列の2列分の幅がある。
                #expect(key.width >= (layout.form == .flick ? 0.5 : 1))
            }
        }
    }

    @Test func everyLayoutCanReachTheOtherFacesAndEssentialKeys() {
        for context in Self.contexts {
            let layout = KeyLayout(context)
            let commands = Set(options(layout).map(\.command))
            #expect(commands.isSuperset(of: [.input(.enter), .input(.backspace)]))
            #expect(commands.contains(.nextKeyboard) == context.showsNextKeyboardKey)
            for face in Face.allCases {
                #expect(commands.contains(.switchFace(face)) == (face != context.face), "\(context)")
            }
            let startsConversion = context.settings.mode == .skk && context.face == .japanese
            #expect(commands.contains(.input(.startConversion)) == startsConversion, "\(context)")
            #expect(commands.contains(.toggleKatakana) == (context.face == .japanese), "\(context)")
        }
    }

    private func letters(_ layout: AlphabetLayout, isShifted: Bool = false) -> [String] {
        options(KeyLayout(LayoutContext(
            settings: .init(alphabetLayout: layout), face: .alphabet, isShifted: isShifted
        ))).compactMap { option in
            guard case .input(.text(let text)) = option.command, text.count == 1, text.first!.isLetter else { return nil }
            return text
        }.sorted()
    }
    private static let lowercase = "abcdefghijklmnopqrstuvwxyz".map(String.init)
    private static let uppercase = lowercase.map { $0.uppercased() }

    @Test func konishiHasEachLetterOnceInEachCase() {
        #expect(letters(.konishi) == Self.lowercase)
        #expect(letters(.konishi, isShifted: true) == Self.uppercase)
    }

    @Test func onishiHasBothCasesWithoutAShiftKey() {
        #expect(letters(.onishi) == Self.uppercase + Self.lowercase)
        let layout = KeyLayout(LayoutContext(settings: .init(), face: .alphabet))
        #expect(!layout.keys.contains { $0.role == .shift })
        #expect(layout.keys.first { $0.tap.label == "q" }?.flicks[.up]?.label == "Q")
        #expect(layout.keys.first { $0.tap.label == "q" }?.flicks[.down]?.label == "1")
    }

    @Test func onishiRomajiHasEachLetterOnceAndJapanesePunctuation() {
        let layout = KeyLayout(LayoutContext(settings: .init(japaneseLayout: .onishiRomaji)))
        let letters = options(layout).compactMap { option -> Character? in
            guard case .input(.romaji(let character)) = option.command else { return nil }
            return character
        }
        #expect(String(letters.sorted()) == "abcdefghijklmnopqrstuvwxyz")
        let rows = (0..<3).map { y in layout.keys.filter { $0.y == Double(y) }.map(\.tap.label).joined() }
        #expect(rows == ["qlu、。fwryp", "eiaoーktnsh", "zxcv・gdmjb"])
        #expect(layout.keys.first { $0.tap.label == "k" }?.flicks[.up]?.command == .input(.startConversionWithRomaji("k")))
        let standard = KeyLayout(LayoutContext(settings: .init(mode: .standard, japaneseLayout: .onishiRomaji)))
        #expect(standard.keys.first { $0.tap.label == "k" }?.flicks[.up]?.command == .input(.text("K")))
    }

    @Test func flickFacesHaveSeparateCursorKeysAndADismissKey() {
        for context in Self.contexts where KeyLayout(context).form == .flick {
            let taps = KeyLayout(context).keys.map(\.tap.command)
            #expect(taps.filter { $0 == .input(.cursor(-1)) }.count == 1, "\(context)")
            #expect(taps.filter { $0 == .input(.cursor(1)) }.count == 1, "\(context)")
            #expect(taps.filter { $0 == .dismissKeyboard }.count == 1, "\(context)")
        }
    }

    @Test func dialerIsArrangedLikeAPhone() {
        let layout = KeyLayout(LayoutContext(settings: .init(), face: .number))
        let rows = (0..<4).map { y in
            layout.keys.filter { $0.role == .character && $0.y == Double(y) }.map(\.tap.label).joined()
        }
        #expect(rows == ["123", "456", "789", "*0#"])
    }

    @Test func onishiRowsMatchThePublishedLayout() {
        let layout = KeyLayout(LayoutContext(settings: .init(), face: .alphabet))
        let rows = (0..<3).map { y in
            layout.keys.filter { $0.y == Double(y) }.sorted { $0.x < $1.x }.map(\.tap.label).joined()
        }
        #expect(rows == ["qlu,.fwryp", "eiao-ktnsh", "zxcv;gdmjb"])
    }

    @Test func qwertyDiffersFromOnishiOnlyInTheArrangement() {
        func layout(_ settings: KeyboardSettings, _ face: Face) -> KeyLayout {
            KeyLayout(LayoutContext(settings: settings, face: face))
        }
        func rows(_ layout: KeyLayout) -> [String] {
            (0..<3).map { y in
                layout.keys.filter { $0.y == Double(y) }.sorted { $0.x < $1.x }.map(\.tap.label).joined()
            }
        }
        func labels(_ layout: KeyLayout) -> [String] { options(layout).map(\.label).sorted() }
        let alphabet = layout(.init(alphabetLayout: .qwerty), .alphabet)
        #expect(rows(alphabet) == ["qwertyuiop", "asdfghjkl-", "zxcvbnm,.;"])
        #expect(labels(alphabet) == labels(layout(.init(), .alphabet)))
        for mode in ConversionMode.allCases {
            let romaji = layout(.init(mode: mode, japaneseLayout: .qwertyRomaji), .japanese)
            #expect(rows(romaji) == ["qwertyuiop", "asdfghjklー", "zxcvbnm、。・"])
            #expect(labels(romaji) == labels(layout(.init(mode: mode, japaneseLayout: .onishiRomaji), .japanese)))
        }
    }

    @Test(arguments: [Face.alphabet, .number])
    func keyboardsTypeAllASCIISymbolsWithoutSwitchingFaces(face: Face) {
        for flag in [false, true] {
            let layout = KeyLayout(LayoutContext(
                settings: .init(numberLayout: .keyboard), face: face, showsNextKeyboardKey: flag
            ))
            let texts = Set(options(layout).compactMap { option -> String? in
                switch option.command {
                case .input(.text(let text)), .input(.space(let text)): text
                default: nil
                }
            })
            let ascii = (0x20...0x7E).map { Character(UnicodeScalar($0)!) }
                .filter { face == .alphabet || !$0.isLetter }.map(String.init)
            #expect(ascii.filter { !texts.contains($0) } == [])
        }
    }

    @Test func kanaFaceCoversTheSyllabary() {
        let kana = Set(options(KeyLayout(LayoutContext(settings: .init()))).map(\.label))
        let syllabary = "あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをんー"
        #expect(kana.isSuperset(of: syllabary.map(String.init)))
    }
}

@Suite struct KeyboardSettingsTests {
    @Test func roundTripsAndFallsBackToDefaults() throws {
        let name = "SkkishTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(KeyboardSettings(defaults: defaults) == KeyboardSettings())
        let settings = KeyboardSettings(
            mode: .standard, japaneseLayout: .onishiRomaji, alphabetLayout: .konishi, numberLayout: .keyboard
        )
        settings.save(to: defaults)
        #expect(KeyboardSettings(defaults: defaults) == settings)
        defaults.set("unknown", forKey: "conversionMode")
        #expect(KeyboardSettings(defaults: defaults).mode == .skk)
    }
}
