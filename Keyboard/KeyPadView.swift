import SkkishCore
import UIKit

/// キーの配置と、タップ・フリック・長押しの判定。
final class KeyPadView: UIView {
    private static let maximumFlickPadWidth: CGFloat = 520
    private static let edgeWidth: CGFloat = 16
    /// 文字の上でこの時間だけ止まったら、その文字から変換を始める。
    private static let holdDuration = Duration.milliseconds(150)

    var onCommand: ((KeyCommand) -> Void)?
    /// 長押しでキーボード一覧を出すために、実際の`UIButton`が要る。
    let nextKeyboardButton = UIButton()
    var isConversionActive = false {
        didSet { keyView(.startConversion)?.isActive = isConversionActive }
    }

    private var startsConversionByHolding = false
    private var layout: KeyLayout?
    private var keyViews: [KeyView] = []
    private var tracker = PressTracker<UITouch>(keys: [], frames: [])
    private var repeating: (touch: UITouch, task: Task<Void, Never>)?
    private var holding: (selection: PressTracker<UITouch>.Selection, task: Task<Void, Never>)?
    private let bubble = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        nextKeyboardButton.accessibilityLabel = "次のキーボード"
        bubble.textAlignment = .center
        bubble.font = .systemFont(ofSize: 28)
        bubble.adjustsFontSizeToFitWidth = true
        bubble.backgroundColor = .systemBlue
        bubble.textColor = .white
        bubble.layer.cornerRadius = KeyView.cornerRadius
        bubble.layer.cornerCurve = .continuous
        bubble.layer.masksToBounds = true
        bubble.isHidden = true
        bubble.isAccessibilityElement = false
        addSubview(nextKeyboardButton)
        addSubview(bubble)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ layout: KeyLayout, isShiftLocked: Bool, isKatakana: Bool, startsConversionByHolding: Bool) {
        self.startsConversionByHolding = startsConversionByHolding
        if layout != self.layout {
            self.layout = layout
            keyViews.forEach { $0.removeFromSuperview() }
            keyViews = layout.keys.map { KeyView(key: $0, form: layout.form) }
            for view in keyViews {
                // VoiceOverではフリックできないので、同じことをアクションでできるようにする。
                view.accessibilityCustomActions = view.key.flicks.values.map { option in
                    UIAccessibilityCustomAction(name: option.label) { [weak self] _ in
                        self?.onCommand?(option.command)
                        return true
                    }
                }
                insertSubview(view, belowSubview: nextKeyboardButton)
            }
            setNeedsLayout()
            layoutIfNeeded()
        }
        keyView(.shift)?.isActive = isShiftLocked
        keyViews.first { view in
            ([view.key.tap] + view.key.flicks.values).contains { $0.command == .toggleKatakana }
        }?.isActive = isKatakana
    }

    func setTitles(_ titles: [Key.Role: String]) {
        for (role, title) in titles { keyView(role)?.title = title }
    }

    private func keyView(_ role: Key.Role) -> KeyView? { keyViews.first { $0.key.role == role } }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let layout else { return }
        // iPadでは、フリックの面を親指の届く幅で右に寄せる。
        let width = layout.form == .flick ? min(bounds.width, Self.maximumFlickPadWidth) : bounds.width
        let unit = CGSize(width: width / layout.columns, height: bounds.height / layout.rows)
        for view in keyViews {
            let key = view.key
            view.frame = CGRect(
                x: bounds.width - width + key.x * unit.width, y: key.y * unit.height,
                width: key.width * unit.width, height: key.height * unit.height
            )
        }
        nextKeyboardButton.frame = keyView(.nextKeyboard)?.frame ?? .zero
        // ポップアップの表示でもここに来るので、配置が変わったときだけ押下をやり直す。
        if tracker.keys != layout.keys {
            cancelPresses()
        } else if tracker.frames != keyViews.map(\.frame) {
            let touches = tracker.ids
            cancelPresses()
            touches.forEach(press)
        }
    }

    // MARK: - タッチ

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            stopRepeating()
            stopHolding()
            press(touch)
            // 先に押されていたキーで配列が切り替わったら、新しい配列で押し直す。
            if !tracker.ids.contains(touch) { press(touch) }
            showSelection(for: touch)
            startRepeatingIfNeeded(touch)
            waitForHold(touch)
        }
    }

    private func press(_ touch: UITouch) {
        let commands = tracker.began(touch, at: touch.location(in: self))
        commands.forEach { onCommand?($0) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let point = touch.location(in: self)
            tracker.moved(touch, to: point).forEach { onCommand?($0) }
            showSelection(for: touch)
            repeatSlideAtEdge(touch, x: point.x)
            waitForHold(touch)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            // 先に押されていたキーを離しただけなら、いま押しているキーの判定は続ける。
            if tracker.ids.contains(touch) { stopHolding() }
            let command = tracker.ended(touch)
            showSelection(for: nil)
            if let command { onCommand?(command) }
            if repeating?.touch == touch { stopRepeating() }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        cancelPresses()
    }

    /// 押されているキーを、入力せずに離したことにする。
    func cancelPresses() {
        if let layout {
            tracker = PressTracker(keys: layout.keys, frames: keyViews.map(\.frame))
        }
        stopRepeating()
        stopHolding()
        showSelection(for: nil)
    }

    private func stopHolding() {
        holding?.task.cancel()
        holding = nil
    }

    /// フリックの途中を長押しと間違えないように、選んでいる文字が変わるたびに数え直す。
    private func waitForHold(_ touch: UITouch) {
        guard startsConversionByHolding, let selection = tracker.selection(for: touch),
              selection != holding?.selection else { return }
        stopHolding()
        holding = (selection, Task { [weak self] in
            try? await Task.sleep(for: Self.holdDuration)
            guard !Task.isCancelled, let self else { return }
            tracker.hold(touch)
            showSelection(for: touch)
        })
    }

    private func stopRepeating() {
        repeating?.task.cancel()
        repeating = nil
    }

    private func startRepeatingIfNeeded(_ touch: UITouch) {
        let isBackspace: Bool
        switch tracker.selection(for: touch)?.option.command {
        case .input(.backspace): isBackspace = true
        case .input(.cursor): isBackspace = false
        default: return
        }
        startRepeating(touch, after: 450, accelerates: isBackspace)
    }

    /// 空白キーは画面の端に近いこともあるので、端まで滑らせて止めている間はカーソルを動かし続ける。
    private func repeatSlideAtEdge(_ touch: UITouch, x: CGFloat) {
        guard let offset = tracker.slideOffset(for: touch) else { return }
        let isAtEdge = offset < 0 ? x < Self.edgeWidth : x > bounds.width - Self.edgeWidth
        if !isAtEdge {
            stopRepeating()
        } else if repeating == nil {
            startRepeating(touch, after: 250, accelerates: false)
        }
    }

    private func startRepeating(_ touch: UITouch, after delay: Int, accelerates: Bool) {
        repeating = (touch, Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delay))
            var count = 0
            while !Task.isCancelled {
                self?.repeatInput(of: touch)
                count += 1
                // 長い文をすぐ消せるように、押し続けるほど速くする。カーソルは行き過ぎないように一定にする。
                let interval = accelerates && count > 30 ? 25 : accelerates && count > 10 ? 45 : 80
                try? await Task.sleep(for: .milliseconds(interval))
            }
        })
    }

    private func repeatInput(of touch: UITouch) {
        if let command = tracker.repeated(touch) { onCommand?(command) }
    }

    private func showSelection(for touch: UITouch?) {
        let selection = touch.flatMap { tracker.selection(for: $0) }
        for (index, view) in keyViews.enumerated() where view.isPressed != (index == selection?.key) {
            view.isPressed.toggle()
        }
        // 「小゛゜」は文字を入れるキーではないので、色の変化だけで示す。
        guard let selection, selection.option.command != .input(.transformKana),
              keyViews[selection.key].key.role == .character || selection.isFlick
        else {
            bubble.isHidden = true
            return
        }
        let key = keyViews[selection.key].frame
        let size = CGSize(width: max(48, min(key.width, 72)), height: 48)
        bubble.text = selection.option.label
        bubble.frame = CGRect(
            x: min(max(key.midX - size.width / 2, 0), bounds.width - size.width),
            y: max(key.minY - size.height, -CandidateBar.height), width: size.width, height: size.height
        )
        bubble.isHidden = false
        bringSubviewToFront(bubble)
    }
}
