import SkkishCore
import UIKit

/// キー1個の表示。タッチは`KeyPadView`がまとめて扱う。
final class KeyView: UIView {
    let key: Key
    private let face = UIView()
    private let label = UILabel()
    private let hints: [FlickDirection: UILabel]

    var title: String { didSet { label.text = title } }
    var isPressed = false { didSet { updateColors() } }
    var isActive = false { didSet { updateColors() } }

    init(key: Key, form: KeyLayout.Form) {
        self.key = key
        title = key.tap.label
        // かな面は規則的なので、中央の文字だけを見せる。
        let isRegularKana = if case .input(.kana) = key.tap.command { key.flicks.count == 4 } else { false }
        let isCursor = if case .input(.cursor) = key.tap.command { true } else { false }
        let showsHints = key.role != .space && !isCursor && !isRegularKana
        // 大文字と変換開始はどの文字のキーでも同じなので、記号だけを見せる。
        let visible = key.flicks.filter {
            if case .input(.startConversionWithRomaji) = $0.value.command { return false }
            return form == .flick || $0.value.label != key.tap.label.uppercased()
        }
        hints = showsHints ? visible.mapValues { option in
            let hint = UILabel()
            hint.text = option.label
            hint.font = .systemFont(ofSize: form == .pc ? 9 : 11)
            hint.textAlignment = .center
            return hint
        } : [:]
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        face.layer.cornerRadius = 6
        face.layer.shadowOffset = CGSize(width: 0, height: 1)
        face.layer.shadowOpacity = 0.25
        face.layer.shadowRadius = 0
        label.text = title
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        label.font = .systemFont(ofSize: key.role == .character ? 22 : 15)
        addSubview(face)
        face.addSubview(label)
        hints.values.forEach(face.addSubview)
        updateColors()

        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
        accessibilityLabel = Self.spokenName(of: key)
        accessibilityIdentifier = "key-\(key.tap.label)"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        face.frame = bounds.insetBy(dx: 2.5, dy: 3.5)
        label.frame = face.bounds.insetBy(dx: 2, dy: 2)
        let size = CGSize(width: 26, height: 13)
        for (direction, hint) in hints {
            let center: CGPoint = switch direction {
            case .left: CGPoint(x: 13, y: face.bounds.midY)
            case .up: CGPoint(x: face.bounds.midX, y: 8)
            case .right: CGPoint(x: face.bounds.maxX - 13, y: face.bounds.midY)
            case .down: CGPoint(x: face.bounds.midX, y: face.bounds.maxY - 8)
            }
            hint.frame = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        }
    }

    private func updateColors() {
        let normal: UIColor = key.role == .character ? .characterKey : .functionKey
        let pressed: UIColor = key.role == .character ? .functionKey : .characterKey
        face.backgroundColor = isActive ? .systemBlue : (isPressed ? pressed : normal)
        label.textColor = isActive ? .white : .label
        hints.values.forEach { $0.textColor = isActive ? .white : .secondaryLabel }
    }

    private static func spokenName(of key: Key) -> String {
        switch key.role {
        case .backspace: "削除"
        case .shift: "シフト"
        case .nextKeyboard: "次のキーボード"
        case .startConversion: "変換開始"
        case .character, .function, .space, .enter: key.tap.label
        }
    }
}

private extension UIColor {
    static let characterKey = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.42, alpha: 1) : .white }
    static let functionKey = UIColor {
        $0.userInterfaceStyle == .dark ? UIColor(white: 0.27, alpha: 1) : UIColor(red: 0.67, green: 0.69, blue: 0.73, alpha: 1)
    }
}
