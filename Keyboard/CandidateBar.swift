import SkkishCore
import UIKit

final class CandidateBar: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    static let height: CGFloat = 44

    var onSelect: ((Int) -> Void)?
    var onAccessory: ((Accessory) -> Void)?
    var onToggleList: (() -> Void)?
    var onUndo: (() -> Void)?

    /// 右端に固定するボタン。
    enum Accessory {
        case register, openWordList, closeWordList

        var title: String {
            switch self {
            case .register: "登録"
            case .openWordList: "登録語"
            case .closeWordList: "閉じる"
            }
        }
        var spokenName: String {
            switch self {
            case .register: "単語を登録"
            case .openWordList: "登録した単語の一覧"
            case .closeWordList: "一覧を閉じる"
            }
        }
        var identifier: String {
            switch self {
            case .register: "register-word"
            case .openWordList: "open-word-list"
            case .closeWordList: "close-word-list"
            }
        }
    }

    private var accessory: Accessory?

    private var candidates: [ConversionCandidate] = []
    private var selected: Int?
    private let hintLabel = UILabel()
    private let collection: UICollectionView
    private let accessoryButton = UIButton(type: .system)
    private static let accessoryWidth: CGFloat = 74
    private let listButton = UIButton(type: .system)
    private static let listButtonWidth: CGFloat = 44
    private var isListOpen = false
    private let separator = UIView()
    private let undoButton = UIButton(type: .system)
    private var undoTitle: String?

    override init(frame: CGRect) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        if #available(iOS 26, *) {
            // 端のぼかし効果が、背の低いこの行では候補の文字にまでかかる。
            for effect in [collection.topEdgeEffect, collection.leftEdgeEffect, collection.bottomEdgeEffect, collection.rightEdgeEffect] {
                effect.isHidden = true
            }
        }
        collection.dataSource = self
        collection.delegate = self
        collection.register(CandidateCell.self, forCellWithReuseIdentifier: "candidate")
        hintLabel.font = .systemFont(ofSize: 14)
        hintLabel.textColor = .secondaryLabel
        accessoryButton.isHidden = true
        accessoryButton.addAction(UIAction { [weak self] _ in
            guard let self, let accessory else { return }
            onAccessory?(accessory)
        }, for: .touchUpInside)
        addSubview(collection)
        addSubview(hintLabel)
        addSubview(accessoryButton)
        listButton.accessibilityIdentifier = "toggle-candidate-list"
        listButton.addAction(UIAction { [weak self] _ in self?.onToggleList?() }, for: .touchUpInside)
        addSubview(listButton)
        undoButton.isHidden = true
        undoButton.accessibilityIdentifier = "undo-commit"
        undoButton.addAction(UIAction { [weak self] _ in self?.onUndo?() }, for: .touchUpInside)
        addSubview(undoButton)
        separator.backgroundColor = .separator
        addSubview(separator)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 候補が多くてもすぐ押せるように、ボタンは右端に固定する。
        let (button, rest) = bounds.divided(atDistance: accessoryButton.isHidden ? 0 : Self.accessoryWidth, from: .maxXEdge)
        accessoryButton.frame = button
        listButton.isHidden = !isListOpen && !overflows(rest.width)
        let (toggle, list) = rest.divided(atDistance: listButton.isHidden ? 0 : Self.listButtonWidth, from: .maxXEdge)
        listButton.frame = toggle
        separator.isHidden = listButton.isHidden
        separator.frame = CGRect(x: toggle.minX, y: 12, width: 1, height: bounds.height - 24)
        collection.frame = list
        hintLabel.frame = list.insetBy(dx: 14, dy: 0)
        undoButton.frame = CGRect(
            x: 4, y: 0, width: min(undoButton.intrinsicContentSize.width, list.width - 4), height: bounds.height
        )
    }

    /// 押せる範囲は行の高さいっぱいのまま、背景だけを小さいカプセル型にする。
    private static func capsule(_ title: String, symbol: String?, leading: CGFloat = 4, trailing: CGFloat = 8) -> UIButton.Configuration {
        var configuration = UIButton.Configuration.plain()
        configuration.attributedTitle = AttributedString(
            title, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 14, weight: .medium)])
        )
        if let symbol {
            configuration.image = UIImage(systemName: symbol)
            configuration.preferredSymbolConfigurationForImage = .init(pointSize: 11, weight: .semibold)
            configuration.imagePadding = 3
        }
        configuration.baseForegroundColor = .label
        configuration.contentInsets = .init(top: 0, leading: leading, bottom: 0, trailing: trailing)
        configuration.titleLineBreakMode = .byTruncatingTail
        configuration.background.backgroundColor = .tertiarySystemFill
        configuration.background.cornerRadius = 15
        configuration.background.backgroundInsets = .init(top: 7, leading: 2, bottom: 7, trailing: 6)
        return configuration
    }

    private func overflows(_ width: CGFloat) -> Bool {
        var total: CGFloat = 0
        return candidates.contains { candidate in
            total += CandidateCell.width(of: candidate)
            return total > width
        }
    }

    func show(
        _ candidates: [ConversionCandidate], selected: Int?, hint: String, accessory: Accessory?, isListOpen: Bool,
        undoTitle: String?
    ) {
        hintLabel.text = undoTitle == nil ? hint : ""
        if undoTitle != self.undoTitle {
            self.undoTitle = undoTitle
            undoButton.isHidden = undoTitle == nil
            undoButton.configuration = undoTitle.map {
                Self.capsule($0, symbol: "arrow.uturn.backward", leading: 14, trailing: 18)
            }
            undoButton.accessibilityLabel = undoTitle.map { "\($0)の確定を取り消す" }
            setNeedsLayout()
        }
        if isListOpen != self.isListOpen || listButton.configuration == nil {
            self.isListOpen = isListOpen
            var configuration = UIButton.Configuration.plain()
            configuration.image = UIImage(systemName: isListOpen ? "chevron.up" : "chevron.down")
            configuration.preferredSymbolConfigurationForImage = .init(pointSize: 15, weight: .medium)
            configuration.baseForegroundColor = .label
            listButton.configuration = configuration
            listButton.accessibilityLabel = isListOpen ? "候補の一覧を閉じる" : "候補の一覧"
            setNeedsLayout()
        }
        if accessory != self.accessory {
            self.accessory = accessory
            accessoryButton.isHidden = accessory == nil
            accessoryButton.configuration = accessory.map { Self.capsule($0.title, symbol: $0 == .register ? "plus" : nil) }
            accessoryButton.accessibilityLabel = accessory?.spokenName
            accessoryButton.accessibilityIdentifier = accessory?.identifier
            setNeedsLayout()
        }
        let isSameList = candidates == self.candidates
        guard !isSameList || selected != self.selected else { return }
        self.candidates = candidates
        self.selected = selected
        if isSameList {
            // 候補が多いと全体の作り直しは重いので、見えている候補の色だけを変える。
            for case let cell as CandidateCell in collection.visibleCells {
                if let item = collection.indexPath(for: cell)?.item { cell.show(candidates[item], isSelected: item == selected) }
            }
        } else {
            collection.reloadData()
            setNeedsLayout()
        }
        if let selected {
            layoutIfNeeded()
            collection.scrollToItem(at: IndexPath(item: selected, section: 0), at: .centeredHorizontally, animated: false)
        } else if !isSameList {
            collection.contentOffset = .zero
        }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        candidates.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "candidate", for: indexPath)
        if let cell = cell as? CandidateCell {
            cell.show(candidates[indexPath.item], isSelected: indexPath.item == selected)
        }
        return cell
    }

    func collectionView(
        _ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        CGSize(width: CandidateCell.width(of: candidates[indexPath.item]), height: Self.height)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(indexPath.item)
    }
}

final class CandidateCell: UICollectionViewCell {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.textAlignment = .center
        label.layer.cornerRadius = 8
        label.layer.masksToBounds = true
        contentView.addSubview(label)
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = contentView.bounds.insetBy(dx: 3, dy: 5)
    }

    static func width(of candidate: ConversionCandidate) -> CGFloat {
        max(44, ceil(attributedText(candidate, isSelected: false).size().width) + 24)
    }

    private static func attributedText(_ candidate: ConversionCandidate, isSelected: Bool) -> NSAttributedString {
        let text = NSMutableAttributedString(string: candidate.text, attributes: [
            .font: UIFont.systemFont(ofSize: 18), .foregroundColor: isSelected ? UIColor.white : .label,
        ])
        if let annotation = candidate.annotation {
            let shortened = annotation.count > 12 ? annotation.prefix(12) + "…" : annotation
            text.append(NSAttributedString(string: " " + shortened, attributes: [
                .font: UIFont.systemFont(ofSize: 11), .foregroundColor: isSelected ? UIColor.white : .secondaryLabel,
            ]))
        }
        return text
    }

    func show(_ candidate: ConversionCandidate, isSelected: Bool) {
        label.attributedText = Self.attributedText(candidate, isSelected: isSelected)
        label.backgroundColor = isSelected ? .systemBlue : .clear
        accessibilityLabel = candidate.text
        accessibilityValue = candidate.annotation
        accessibilityIdentifier = "candidate-\(candidate.text)"
        accessibilityTraits = isSelected ? [.button, .selected] : .button
    }
}
