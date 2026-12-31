import OSLog
import SkkishConversion
import SkkishCore
import UIKit

final class KeyboardViewController: UIInputViewController {
    private enum Shift { case off, once, locked }
    /// 候補行の下に出すもの。
    private enum Panel { case keys, wordList, candidateList }

    private static let logger = Logger(subsystem: "Skkish", category: "Keyboard")

    /// 学習の保存先がプロセスで1つなので、キーボードが作り直されても同じものを使う。
    private static weak var sharedMozc: MozcConverter?

    private var settings = KeyboardSettings()
    private var converter: (any KanaKanjiConverting)?
    private var engine: InputEngine?
    private var dictionaryDate: Date?
    private var isDictionaryMissing = false
    private var face = Face.japanese
    /// いまの入力欄の種類に合うモード。
    private var fieldFace = Face.japanese
    private var shift = Shift.off
    private var lastShiftTap = Date.distantPast

    private let candidateBar = CandidateBar()
    private let pad = KeyPadView()
    private let wordList = WordListView()
    private let candidateList = CandidateListView()
    private var panel = Panel.keys
    private var heightConstraint: NSLayoutConstraint?
    private var documentCheck: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        pad.nextKeyboardButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        pad.onCommand = { [weak self] in self?.perform($0) }
        candidateBar.onSelect = { [weak self] index in
            guard let self, let engine else { return }
            apply(engine.selectCandidate(at: index))
        }
        candidateBar.onAccessory = { [weak self] in self?.perform($0) }
        candidateBar.onToggleList = { [weak self] in
            guard let self else { return }
            setPanel(panel == .candidateList ? .keys : .candidateList)
            refreshState()
        }
        candidateBar.onUndo = { [weak self] in
            guard let self, let engine else { return }
            apply(engine.undoCommit())
            // 英字や数字に移ったあとでも、日本語のキーで選び直せるようにする。
            if face != .japanese {
                face = .japanese
                shift = .off
                reloadLayout()
            }
        }
        candidateList.onSelect = { [weak self] index in
            guard let self, let engine else { return }
            setPanel(.keys)
            apply(engine.selectCandidate(at: index))
        }
        candidateList.isHidden = true
        wordList.isHidden = true
        wordList.onDelete = { [weak self] word in
            (self?.converter as? SKKConverter)?.remove(word)
            self?.saveLearning()
        }
        for subview in [candidateBar, pad, wordList, candidateList] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            // 完全に透明な場所を触っても、キーボード拡張には届かない。文字の間も押せるように、見えない濃さの色を敷く。
            subview.backgroundColor = UIColor(white: 0.5, alpha: 0.01)
            view.addSubview(subview)
        }
        let height = view.heightAnchor.constraint(equalToConstant: 260)
        height.priority = .init(999)
        heightConstraint = height
        NSLayoutConstraint.activate([
            height,
            candidateBar.topAnchor.constraint(equalTo: view.topAnchor),
            candidateBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            candidateBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            candidateBar.heightAnchor.constraint(equalToConstant: CandidateBar.height),
            pad.topAnchor.constraint(equalTo: candidateBar.bottomAnchor),
            pad.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pad.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pad.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            wordList.topAnchor.constraint(equalTo: pad.topAnchor),
            wordList.leadingAnchor.constraint(equalTo: pad.leadingAnchor),
            wordList.trailingAnchor.constraint(equalTo: pad.trailingAnchor),
            wordList.bottomAnchor.constraint(equalTo: pad.bottomAnchor),
            candidateList.topAnchor.constraint(equalTo: pad.topAnchor),
            candidateList.leadingAnchor.constraint(equalTo: pad.leadingAnchor),
            candidateList.trailingAnchor.constraint(equalTo: pad.trailingAnchor),
            candidateList.bottomAnchor.constraint(equalTo: pad.bottomAnchor),
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let stored = KeyboardSettings(defaults: KeyboardSettings.sharedDefaults())
        if engine == nil || stored != settings {
            settings = stored
            makeEngine()
        }
        engine?.endKatakana()
        followFieldType()
        reloadDictionaries()
        setPanel(.keys)
        reloadLayout()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // 長押しの途中で閉じても、繰り返しが続かないようにする。
        pad.cancelPresses()
        if let engine { apply(engine.commitAll()) }
        saveLearning()
    }

    private func saveLearning() {
        do {
            try converter?.saveLearning()
        } catch {
            Self.logger.error("学習の保存に失敗: \(error)")
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        reloadLayout()
    }

    /// 学習データは拡張自身の領域に置くため、フルアクセスは要らない。
    private func makeEngine() {
        let directory = URL.applicationSupportDirectory
        let mozc = settings.mode == .standard ? Self.loadMozc(profileDirectory: directory.appending(path: "Mozc")) : nil
        // Mozcを始められないときは、SKK辞書で変換する。
        let converter: any KanaKanjiConverting = mozc ?? SKKConverter(
            dictionary: nil, terms: Self.loadTerms(),
            userDictionary: SKKUserDictionary(url: directory.appending(path: "user-dictionary.json"))
        )
        dictionaryDate = nil
        self.converter = converter
        engine = InputEngine(mode: settings.mode, converter: converter)
    }

    private static func loadMozc(profileDirectory: URL) -> MozcConverter? {
        if let sharedMozc { return sharedMozc }
        do {
            let mozc = try MozcConverter(profileDirectory: profileDirectory)
            sharedMozc = mozc
            return mozc
        } catch {
            logger.error("Mozcを始められません: \(error)")
            return nil
        }
    }

    /// 数学・情報・ビジネスなどの用語。Scripts/build-terms.pyで作り、拡張に同梱する。
    private static func loadTerms() -> SKKDictionary? {
        do {
            guard let url = Bundle.main.url(forResource: "terms", withExtension: "compiled") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try SKKDictionary(contentsOf: url)
        } catch {
            logger.error("用語の辞書を読めません: \(error)")
            return nil
        }
    }

    /// アプリが入れた辞書と、ほかのアプリで登録した単語を取り込む。
    private func reloadDictionaries() {
        guard let converter = converter as? SKKConverter else {
            isDictionaryMissing = false
            return
        }
        converter.reloadUserDictionary()
        let store = DictionaryStore.shared()
        let date = store?.installedDate
        if date != dictionaryDate {
            do {
                converter.dictionary = date == nil ? nil : try store?.load()
                dictionaryDate = date
            } catch {
                converter.dictionary = nil
                Self.logger.error("辞書を読めません: \(error)")
            }
        }
        isDictionaryMissing = converter.dictionary == nil
    }

    // MARK: - 表示

    private func reloadLayout() {
        let isPad = traitCollection.userInterfaceIdiom == .pad && traitCollection.horizontalSizeClass == .regular
        let layout = KeyLayout(layoutContext)
        let isFlick = layout.form == .flick
        let rowHeight: CGFloat = if isPad {
            isFlick ? 76 : 64
        } else if traitCollection.verticalSizeClass == .compact {
            40
        } else {
            isFlick ? 64 : 54
        }
        let height = CandidateBar.height + rowHeight * CGFloat(layout.rows)
        if heightConstraint?.constant != height { heightConstraint?.constant = height }
        pad.show(
            layout, isShiftLocked: shift == .locked, isKatakana: engine?.isKatakana == true,
            startsConversionByHolding: layoutContext.startsConversion
        )
        refreshState()
    }

    private var layoutContext: LayoutContext {
        LayoutContext(
            settings: settings, face: face, isShifted: shift != .off,
            isKatakana: engine?.isKatakana == true, showsNextKeyboardKey: needsInputModeSwitchKey
        )
    }

    private func refreshState() {
        guard let engine else { return }
        // 登録を始めたときや未確定文字列が失われたときなど、候補が変わったら一覧を閉じる。
        if panel == .candidateList, engine.candidates != candidateList.candidates { setPanel(.keys) }
        let phase = engine.phase
        let selected = engine.selectedIndex
        var hint = ""
        var titles = (space: "変換", enter: "確定", start: "▽変換")
        switch phase {
        case .idle:
            titles.space = "空白"
            titles.enter = returnKeyTitle
            if let registration = engine.registration {
                titles.enter = registration.word.isEmpty ? "やめる" : "登録"
                hint = "「\(registration.reading.stem)」の単語を入力して「登録」"
            } else if isDictionaryMissing, face == .japanese { hint = "Skkishアプリで辞書をダウンロードしてください" }
        case .composing(let reading):
            if reading.kana.isEmpty {
                titles.space = "空白"
                hint = "▽ 変換する読みを入力"
                titles.start = "取消"
            } else {
                titles.start = "▽送り"
                if selected != nil { titles.space = "次候補" }
            }
        case .selecting:
            titles.space = "次候補"
        }
        switch panel {
        case .keys: break
        case .wordList: hint = "登録した単語"
        case .candidateList: hint = "候補 \(engine.candidates.count)件"
        }
        candidateBar.show(
            panel == .candidateList ? [] : engine.candidates, selected: panel == .candidateList ? nil : selected,
            hint: hint, accessory: accessory(for: engine), isListOpen: panel == .candidateList,
            undoTitle: panel == .keys ? engine.undoableCommit?.text : nil
        )
        pad.setTitles([.space: titles.space, .enter: titles.enter, .startConversion: titles.start])
        pad.isConversionActive = settings.mode == .skk && phase != .idle
    }

    private func accessory(for engine: InputEngine) -> CandidateBar.Accessory? {
        if panel == .wordList { return .closeWordList }
        if engine.canRegisterWord { return .register }
        let isWaiting = engine.phase == .idle && engine.registration == nil && engine.markedText.isEmpty
        return isWaiting && layoutContext.startsConversion ? .openWordList : nil
    }

    private func setPanel(_ next: Panel) {
        guard next != panel else { return }
        panel = next
        // 長押しの途中でキーを隠しても、繰り返しが続かないようにする。
        if next != .keys { pad.cancelPresses() }
        pad.isHidden = next != .keys
        wordList.isHidden = next != .wordList
        candidateList.isHidden = next != .candidateList
        switch next {
        case .keys: break
        case .wordList:
            if let converter = converter as? SKKConverter { wordList.show(converter.registeredWords) }
        case .candidateList:
            guard let engine else { return }
            candidateList.show(engine.candidates, selected: engine.selectedIndex)
        }
    }

    private var returnKeyTitle: String {
        switch textDocumentProxy.returnKeyType {
        case .search, .google, .yahoo: "検索"
        case .send: "送信"
        case .go: "開く"
        case .done: "完了"
        case .next: "次へ"
        default: "改行"
        }
    }

    // MARK: - 入力

    private func perform(_ command: KeyCommand) {
        guard let engine else { return }
        switch command {
        case .input(let action):
            let wasRegistering = engine.registration != nil
            apply(engine.handle(action, contextBefore: textDocumentProxy.documentContextBeforeInput))
            // 登録した単語は、キーボードが突然終了しても残るようにすぐ保存する。
            if wasRegistering, engine.registration == nil { saveLearning() }
            if case .text = action, shift == .once {
                shift = .off
                reloadLayout()
            }
        case .switchFace(let next):
            apply(engine.commitComposition())
            engine.endKatakana()
            face = next
            shift = .off
            reloadLayout()
        case .toggleKatakana:
            apply(engine.toggleKatakana())
            reloadLayout()
        case .shift:
            let isDoubleTap = Date.now.timeIntervalSince(lastShiftTap) < 0.35
            lastShiftTap = .now
            shift = isDoubleTap ? .locked : (shift == .off ? .once : .off)
            reloadLayout()
        case .nextKeyboard:
            advanceToNextInputMode()
        case .dismissKeyboard:
            // 閉じ始めてからでは編集が文書に届かないことがあるので、先に確定する。
            apply(engine.commitAll())
            dismissKeyboard()
        }
    }

    private func perform(_ accessory: CandidateBar.Accessory) {
        guard let engine else { return }
        switch accessory {
        case .register:
            apply(engine.startRegistration())
        case .openWordList, .closeWordList:
            setPanel(accessory == .openWordList ? .wordList : .keys)
            refreshState()
        }
    }

    private func apply(_ edits: [DocumentEdit]) {
        // 前の通知で予約した確認が、これから変える未確定文字列を古い文脈と比べないようにする。
        // 文脈は文書側の通知があるまで更新されないので、ここで予約し直してはいけない。
        documentCheck?.cancel()
        for (index, edit) in edits.enumerated() {
            switch edit {
            case .setMarked(let text):
                let end = NSRange(location: text.utf16.count, length: 0)
                textDocumentProxy.setMarkedText(text, selectedRange: end)
                // `unmarkText`は遅れて効くことがあり、続けて出す次の未確定文字列まで確定してしまう。
                if text.isEmpty, index == edits.count - 1 { textDocumentProxy.unmarkText() }
            case .insert(let text):
                textDocumentProxy.insertText(text)
            case .deleteBackward:
                textDocumentProxy.deleteBackward()
            case .moveCursor(let offset):
                textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
            }
        }
        refreshState()
    }

    // MARK: - 文書側の変更

    /// 入力欄の種類が変わったときだけモードを合わせる。同じ種類の欄では、手で選んだモードを保つ。
    @discardableResult
    private func followFieldType() -> Bool {
        guard let next = textDocumentProxy.keyboardType?.face, next != fieldFace else { return false }
        fieldFace = next
        guard next != face else { return false }
        // 変換中の文字列は前の欄のものなので、新しい欄には入れない。
        engine?.discard()
        engine?.endKatakana()
        face = next
        shift = .off
        setPanel(.keys)
        return true
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        if followFieldType() { reloadLayout() } else { refreshState() }
        checkDocument()
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        checkDocument()
    }

    /// 自分の編集でもこの通知は届き、文脈は遅れて更新される。落ち着くのを待ってから、
    /// 未確定文字列や直前に確定した文字列が文書に残っているかどうかで外部の変更を見分ける。
    private func checkDocument() {
        documentCheck?.cancel()
        guard let engine, !engine.markedText.isEmpty || engine.undoableCommit != nil else { return }
        documentCheck = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            let context = textDocumentProxy.documentContextBeforeInput ?? ""
            if !engine.markedText.isEmpty, !context.hasSuffix(engine.markedText) {
                engine.discard()
                refreshState()
            } else if let commit = engine.undoableCommit, engine.markedText.isEmpty {
                // 文脈は途中で切れることがあるので、短いときは届いた分だけを比べる。
                let expected = commit.documentText
                if context.isEmpty || !(context.hasSuffix(expected) || expected.hasSuffix(context)) {
                    engine.forgetCommit()
                    refreshState()
                }
            }
        }
    }
}

private extension UIKeyboardType {
    var face: Face {
        switch self {
        case .emailAddress, .URL, .asciiCapable: .alphabet
        case .numberPad, .decimalPad, .asciiCapableNumberPad, .phonePad, .numbersAndPunctuation: .number
        case .default, .webSearch, .twitter, .namePhonePad: .japanese
        @unknown default: .japanese
        }
    }
}
