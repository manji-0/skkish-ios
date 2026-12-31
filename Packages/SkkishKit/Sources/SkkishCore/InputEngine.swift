/// 変換対象の読み。
public struct Reading: Equatable, Sendable {
    public var stem: String
    /// 送り仮名。`nil`なら位置が示されていない。空なら、示した直後でまだ入力がない。
    public var okuri: String?

    public init(stem: String = "", okuri: String? = nil) {
        self.stem = stem
        self.okuri = okuri
    }

    public var kana: String { stem + (okuri ?? "") }

    func appending(_ text: String) -> Reading {
        if let okuri { Reading(stem: stem, okuri: okuri + text) } else { Reading(stem: stem + text) }
    }

    func replacingLast(with character: Character) -> Reading {
        if let okuri, !okuri.isEmpty {
            Reading(stem: stem, okuri: okuri.dropLast() + String(character))
        } else {
            Reading(stem: stem.dropLast() + String(character), okuri: okuri)
        }
    }

    /// 末尾の1文字、または送り仮名の開始だけを取り消す。
    func deletingLast() -> Reading {
        guard let okuri else { return Reading(stem: String(stem.dropLast())) }
        return Reading(stem: stem, okuri: okuri.isEmpty ? nil : String(okuri.dropLast()))
    }
}

public struct ConversionCandidate: Equatable, Sendable {
    /// 直前の`candidates(for:)`の結果の中での番号。
    public let id: Int
    public let text: String
    /// この候補が読みの先頭から何文字分を変換したものか。
    public let consumed: Int
    public let annotation: String?
    /// 辞書の語ではなく、読みをかなにしただけの候補。選ばれるまで入力欄には出さない。
    public let isFallback: Bool

    public init(id: Int, text: String, consumed: Int, annotation: String? = nil, isFallback: Bool = false) {
        self.id = id
        self.text = text
        self.consumed = consumed
        self.annotation = annotation
        self.isFallback = isFallback
    }
}

public protocol KanaKanjiConverting: AnyObject {
    func candidates(for reading: Reading) -> [ConversionCandidate]
    /// この語幹に送り仮名の付く語が1つでもあるか。
    func hasOkurigana(after stem: String) -> Bool
    /// 直前の`candidates(for:)`が返した候補の確定を学習させる。
    func didCommit(_ candidate: ConversionCandidate)
    func canRegisterWord(for reading: Reading) -> Bool
    /// - Parameter word: 送り仮名を除いた単語。
    func register(_ word: String, for reading: Reading)
    func endComposition()
    /// 学習した内容をディスクに書き出す。
    func saveLearning() throws
}

extension KanaKanjiConverting {
    public func hasOkurigana(after stem: String) -> Bool { false }
    public func canRegisterWord(for reading: Reading) -> Bool { false }
    public func register(_ word: String, for reading: Reading) {}
}

/// 単語登録の途中の状態。
public struct WordRegistration: Equatable, Sendable {
    public let reading: Reading
    /// 入力済みの単語。送り仮名を含まない。
    public fileprivate(set) var word = ""
}

/// 直前に確定した変換。確定を取り消して、選び直すために覚えておく。
public struct CommittedConversion: Equatable, Sendable {
    public let reading: Reading
    public let text: String
    /// 確定のあとに続けて入力した文字列。
    public fileprivate(set) var tail = ""

    /// 文書のカーソルの直前にあるはずの文字列。
    public var documentText: String { text + tail }
}

/// キー入力のうち、文書や変換状態に作用するもの。
public enum InputAction: Hashable, Sendable {
    case kana(String)
    case romaji(Character)
    case text(String)
    case transformKana
    case startConversion
    /// SKKで大文字を打ったときのように、変換または送り仮名を始めて、その最初の文字を打つ。
    case startConversionWithRomaji(Character)
    case startConversionWithKana(String)
    case space(String)
    case enter
    case backspace
    case cursor(Int)
}

public enum DocumentEdit: Equatable, Sendable {
    /// 下線付きの未確定文字列を置き換える。空文字列で消す。
    case setMarked(String)
    case insert(String)
    case deleteBackward
    case moveCursor(Int)
}

/// キー入力を文書への編集に変える状態機械。
/// SKKモードでは、待機中のかなを直接確定する。
/// 通常変換モードでは、かなをすべて変換の対象にする。
/// どちらでも、読みの入力中から先頭の候補を未確定文字列に出し、見えているとおりに確定する。
public final class InputEngine {
    public enum Phase: Equatable, Sendable {
        case idle
        case composing(Reading)
        case selecting(Reading, index: Int)
    }

    public private(set) var phase: Phase = .idle
    public private(set) var candidates: [ConversionCandidate] = []
    public private(set) var markedText = ""
    /// 単語登録中は、確定した文字列を文書ではなくここに集める。
    public private(set) var registration: WordRegistration?
    public let mode: ConversionMode
    /// 打ったかなを、どの変換モードでもカタカナで直接確定する。SKKモードの変換開始は使える。
    public private(set) var isKatakana = false

    /// 取り消せる確定。離れた場所を書き換えないように、少し打ち進めたら忘れる。
    private var lastCommit: CommittedConversion?
    private static let maximumTailLength = 10
    /// 確定を取り消したとき、その後ろにあった文字列。変換を終えるまで未確定文字列の末尾に付け、終えたら戻す。
    private var restoredTail = ""

    private let converter: any KanaKanjiConverting
    private var romaji = RomajiConverter()
    /// `candidates`を引いたときの読み。
    private var candidateReading = Reading()
    private var edits: [DocumentEdit] = []

    public init(mode: ConversionMode, converter: any KanaKanjiConverting) {
        self.mode = mode
        self.converter = converter
    }

    /// - Parameter contextBefore: カーソルより前の確定済みの文字列。
    public func handle(_ action: InputAction, contextBefore: String? = nil) -> [DocumentEdit] {
        perform {
            switch action {
            case .kana(let kana):
                enter(romaji.finish() + kana)
            case .romaji(let character):
                enterRomaji(character)
            case .text(let text):
                enterText(romaji.finish(), then: text)
            case .transformKana:
                transform(contextBefore: contextBefore)
            case .startConversion:
                if !cancelStart() { startConversion() }
            case .startConversionWithRomaji(let character):
                startConversion()
                enterRomaji(character)
            case .startConversionWithKana(let kana):
                startConversion()
                enter(kana)
            case .space(let space):
                self.space(space)
            case .enter:
                enterKey()
            case .backspace:
                backspace()
            case .cursor(let offset):
                moveCursor(offset)
            }
        }
    }

    public func selectCandidate(at index: Int) -> [DocumentEdit] {
        perform {
            guard candidates.indices.contains(index) else { return }
            _ = romaji.finish()
            commit(candidates[index], of: candidateReading)
        }
    }

    /// いま確定すると入力される候補の番号。
    public var selectedIndex: Int? {
        if case .selecting(_, let index) = phase { index } else { preview == nil ? nil : 0 }
    }

    /// 読みの入力中に、かなの代わりに見せる候補。
    private var preview: ConversionCandidate? {
        guard case .composing = phase, let first = candidates.first, !first.isFallback else { return nil }
        return first
    }

    public var canRegisterWord: Bool {
        guard registration == nil, phase != .idle, restoredTail.isEmpty else { return false }
        return converter.canRegisterWord(for: candidateReading)
    }

    /// いまの読みに対する単語の入力を始める。
    public func startRegistration() -> [DocumentEdit] {
        perform {
            guard canRegisterWord else { return }
            _ = romaji.finish()
            setIdle()
            registration = WordRegistration(reading: candidateReading)
            lastCommit = nil
        }
    }

    public var undoableCommit: CommittedConversion? {
        phase == .idle && registration == nil ? lastCommit : nil
    }

    /// 直前の確定を取り消し、候補を選んでいる状態に戻す。続けて入力した文字列は残す。
    public func undoCommit() -> [DocumentEdit] {
        perform {
            guard undoableCommit != nil else { return }
            insertKana(romaji.finish())
            guard let commit = lastCommit else { return }
            for _ in commit.documentText { edits.append(.deleteBackward) }
            lastCommit = nil
            restoredTail = commit.tail
            compose(commit.reading)
            if let index = candidates.firstIndex(where: { $0.text == commit.text }) {
                phase = .selecting(commit.reading, index: index)
            }
        }
    }

    /// 文書が外から変えられて、確定した文字列がカーソルの直前にないときに呼ぶ。
    public func forgetCommit() { lastCommit = nil }

    /// 読みの入力中なら、読みをカタカナで確定する。そうでなければ、カナモードを切り替える。
    public func toggleKatakana() -> [DocumentEdit] {
        perform {
            flushIntoPhase()
            switch phase {
            case .composing(let reading) where !reading.kana.isEmpty, .selecting(let reading, _):
                commitAsKatakana(reading)
            case .idle, .composing:
                setIdle()
                isKatakana.toggle()
            }
        }
    }

    public func endKatakana() { isKatakana = false }

    /// 変換中の内容を確定する。単語登録は続ける。
    public func commitComposition() -> [DocumentEdit] {
        perform { finishComposition() }
    }

    /// 表示中の内容で確定し、待機状態に戻す。単語登録の途中なら登録をやめ、読みをかなのまま確定する。
    public func commitAll() -> [DocumentEdit] {
        perform {
            finishComposition()
            lastCommit = nil
            guard let reading = registration?.reading else { return }
            registration = nil
            insert(reading.kana)
        }
    }

    /// 文書側で未確定文字列が失われたときに、編集を出さずに状態だけを捨てる。
    public func discard() {
        _ = romaji.finish()
        restoredTail = ""
        setIdle()
        lastCommit = nil
        registration = nil
        markedText = ""
    }

    // MARK: - 入力

    private func enter(_ text: String) {
        commitSelection()
        switch phase {
        case .composing(let reading):
            if reading.okuri == "", startsNextWord(text, after: reading.stem) {
                compose(Reading(stem: reading.stem))
                finishComposition()
                compose(Reading(stem: text))
            } else {
                compose(reading.appending(text))
                selectIfOkuriIsComplete()
            }
        case .idle where mode == .standard && !isKatakana:
            compose(Reading(stem: text))
        case .idle, .selecting:
            insertKana(text)
        }
    }

    private func enterRomaji(_ character: Character) {
        commitSelection()
        let kana = romaji.input(character)
        if !kana.isEmpty { enter(kana) }
        updateCandidates()
    }

    private func enterText(_ kana: String, then text: String) {
        if !kana.isEmpty { enter(kana) }
        commitSelection()
        // SKK辞書は読みの全体を1語として引くので、読みに加えるのは「▽5にん」のような数字だけにする。
        if case .composing(let reading) = phase, mode == .standard || text.allSatisfy(\.isNumber) {
            compose(reading.appending(text))
        } else {
            finishComposition()
            insert(text)
        }
    }

    private func transform(contextBefore: String?) {
        guard romaji.pending.isEmpty else { return }
        switch phase {
        case .composing(let reading):
            guard let last = reading.kana.last, let next = KanaTransform.next(after: last) else { return }
            compose(reading.replacingLast(with: next))
            selectIfOkuriIsComplete()
        case .idle:
            guard let last = (registration?.word ?? contextBefore)?.last, let next = KanaTransform.next(after: last) else { return }
            deleteBackward()
            insert(String(next))
        case .selecting(let reading, _):
            // 送り仮名を打つとすぐ候補が選ばれるので、そのあとの濁点や小書きは送り仮名を直すものとみなす。
            guard let last = reading.okuri?.last, let next = KanaTransform.next(after: last) else { return }
            compose(reading.replacingLast(with: next))
            selectIfOkuriIsComplete()
        }
    }

    /// 読みの途中の変換開始が、送り仮名ではなく次の語の始まりかどうか。
    /// そこに送り仮名の付く語が辞書になく、そこまでの読みだけで語になるなら、次の語とみなす。
    private func startsNextWord(_ text: String, after stem: String) -> Bool {
        func hasWord(_ reading: Reading) -> Bool { converter.candidates(for: reading).first?.isFallback == false }
        guard text != "っ" else { return false }
        // 「さわ▽く」は、このあと濁点を付けて「騒ぐ」になるかもしれない。
        var forms = [text]
        while let next = forms[forms.count - 1].last.flatMap(KanaTransform.next), String(next) != text, forms.count < 3 {
            forms.append(String(next))
        }
        return !forms.contains { hasWord(Reading(stem: stem, okuri: $0)) } && hasWord(Reading(stem: stem))
    }

    /// 変換を始めたが、読みをまだ何も打っていなければ取り消す。
    private func cancelStart() -> Bool {
        guard romaji.pending.isEmpty, case .composing(let reading) = phase, reading.kana.isEmpty else { return false }
        setIdle()
        return true
    }

    private func startConversion() {
        guard mode == .skk else { return }
        flushIntoPhase()
        switch phase {
        case .composing(let reading) where !reading.stem.isEmpty && reading.okuri == nil:
            if preview != nil, !converter.hasOkurigana(after: reading.stem) {
                // 送り仮名はありえないので、次の文字を待たずに確定して、次の語を始める。
                finishComposition()
                compose(Reading())
            } else {
                // 読みの途中では、ここから送り仮名が始まることを示す。
                compose(Reading(stem: reading.stem, okuri: ""))
            }
        case .composing:
            break
        case .idle, .selecting:
            finishComposition()
            compose(Reading())
        }
    }

    private func space(_ space: String) {
        flushIntoPhase()
        switch phase {
        case .composing(let reading) where !reading.kana.isEmpty:
            // 先頭はもう見えているので、次の候補に移る。
            if !candidates.isEmpty { phase = .selecting(reading, index: preview == nil ? 0 : 1 % candidates.count) }
        case .selecting(let reading, let index):
            phase = .selecting(reading, index: (index + 1) % candidates.count)
        case .idle, .composing:
            setIdle()
            insert(space)
        }
    }

    private func enterKey() {
        if phase == .idle, romaji.pending.isEmpty {
            if registration == nil { insert("\n") } else { finishRegistration() }
            return
        }
        flushIntoPhase()
        if case .selecting = phase {
            commitSelection()
        } else if let preview {
            commit(preview, of: candidateReading)
        } else {
            finishComposition()
        }
    }

    private func backspace() {
        if !romaji.pending.isEmpty {
            romaji.deleteLast()
            updateCandidates()
            return
        }
        switch phase {
        case .idle:
            if registration?.word.isEmpty == true { finishRegistration() } else { deleteBackward() }
        case .composing(let reading):
            let rest = reading.deletingLast()
            if reading.kana.isEmpty || (rest.kana.isEmpty && mode == .standard) {
                setIdle()
            } else {
                compose(rest)
            }
        case .selecting(let reading, let index):
            phase = .composing(reading)
            // 先頭の候補は選ぶのをやめても見た目が変わらないので、読みを1文字消す。
            if index == 0, preview != nil { compose(reading.deletingLast()) }
        }
    }

    private func moveCursor(_ offset: Int) {
        switch phase {
        case .idle:
            if romaji.pending.isEmpty, registration == nil {
                edits.append(.moveCursor(offset))
                lastCommit = nil
            }
        case .selecting(let reading, let index):
            let count = candidates.count
            phase = .selecting(reading, index: ((index + offset) % count + count) % count)
        case .composing:
            break
        }
    }

    // MARK: - 状態遷移

    private func compose(_ reading: Reading) {
        phase = .composing(reading)
        updateCandidates()
    }

    /// 末尾の「n」は、続きを打つまでは「ん」とみなして候補を出す。
    private func updateCandidates() {
        guard case .composing(var reading) = phase else { return }
        if romaji.pending == "n" { reading = reading.appending("ん") }
        guard reading != candidateReading || candidates.isEmpty else { return }
        candidateReading = reading
        candidates = reading.kana.isEmpty ? [] : converter.candidates(for: reading)
    }

    /// 送り仮名が決まったら、先頭の候補を選ぶ。「っ」は次の文字まで待つ。
    private func selectIfOkuriIsComplete() {
        guard case .composing(let reading) = phase, let okuri = reading.okuri, !okuri.isEmpty, okuri != "っ",
              candidates.first?.isFallback == false
        else { return }
        phase = .selecting(reading, index: 0)
    }

    private func setIdle() {
        if phase != .idle { converter.endComposition() }
        phase = .idle
        candidates = []
        insert(restoredTail)
        restoredTail = ""
    }

    private func commitSelection() {
        guard case .selecting(let reading, let index) = phase else { return }
        commit(candidates[index], of: reading)
    }

    /// 候補が読みの一部だけを変換したものなら、残りの読みの変換を続ける。
    private func commit(_ candidate: ConversionCandidate, of reading: Reading) {
        insert(candidate.text)
        converter.didCommit(candidate)
        let rest = String(reading.kana.dropFirst(candidate.consumed))
        if registration == nil {
            let converted = rest.isEmpty ? reading : Reading(stem: String(reading.kana.prefix(candidate.consumed)))
            lastCommit = CommittedConversion(reading: converted, text: candidate.text)
        }
        if rest.isEmpty { setIdle() } else { compose(Reading(stem: rest)) }
    }

    private func commitAsKatakana(_ reading: Reading) {
        let katakana = reading.kana.katakana
        if let candidate = candidates.first(where: { $0.text == katakana && $0.consumed == reading.kana.count }) {
            // 候補から選んだときと同じように学習させる。
            commit(candidate, of: reading)
        } else {
            insert(katakana)
            setIdle()
        }
    }

    private func finishComposition() {
        flushIntoPhase()
        if let preview { commit(preview, of: candidateReading) } else { commitSelection() }
        if case .composing(let reading) = phase { insertKana(reading.kana) }
        setIdle()
    }

    /// 単語が空なら登録をやめ、元の読みの変換に戻る。
    private func finishRegistration() {
        guard let registration else { return }
        self.registration = nil
        if registration.word.isEmpty {
            compose(registration.reading)
        } else {
            converter.register(registration.word, for: registration.reading)
            insert(registration.word + (registration.reading.okuri ?? ""))
        }
    }

    private func flushIntoPhase() {
        let kana = romaji.finish()
        if !kana.isEmpty { enter(kana) }
    }

    // MARK: - 編集の出力

    private func insert(_ text: String) {
        guard !text.isEmpty else { return }
        guard registration == nil else {
            registration?.word += text
            return
        }
        edits.append(.insert(text))
        lastCommit?.tail += text
        if let tail = lastCommit?.tail, tail.count > Self.maximumTailLength || tail.contains("\n") { lastCommit = nil }
    }

    private func insertKana(_ kana: String) { insert(isKatakana ? kana.katakana : kana) }

    private func deleteBackward() {
        guard registration == nil else {
            _ = registration?.word.popLast()
            return
        }
        edits.append(.deleteBackward)
        if lastCommit?.tail.popLast() == nil { lastCommit = nil }
    }

    private func perform(_ body: () -> Void) -> [DocumentEdit] {
        body()
        let marked = currentMarkedText
        // 未確定文字列を先に消しておき、挿入や削除が確定済みの文書だけに作用するようにする。
        if !markedText.isEmpty, !edits.isEmpty {
            edits.insert(.setMarked(""), at: 0)
            markedText = ""
        }
        if marked != markedText { edits.append(.setMarked(marked)) }
        markedText = marked
        defer { edits = [] }
        return edits
    }

    private var currentMarkedText: String {
        guard let registration else { return compositionText }
        return "\(registration.reading.kana)【\(registration.word)\(compositionText)】"
    }

    private var compositionText: String {
        switch phase {
        case .idle:
            romaji.pending
        case .composing(let reading):
            if let preview {
                // 末尾の「n」は「ん」として候補に含まれている。
                preview.text + candidateReading.kana.dropFirst(preview.consumed)
                    + (romaji.pending == "n" ? "" : romaji.pending) + restoredTail
            } else {
                reading.kana + romaji.pending + restoredTail
            }
        case .selecting(let reading, let index):
            candidates[index].text + reading.kana.dropFirst(candidates[index].consumed) + romaji.pending + restoredTail
        }
    }
}
