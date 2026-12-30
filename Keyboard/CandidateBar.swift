import SkkishCore
import UIKit

final class CandidateBar: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    static let height: CGFloat = 44

    var onSelect: ((Int) -> Void)?
    var onAccessory: ((Accessory) -> Void)?

    /// 右端に固定するボタン。
    enum Accessory {
        case register, openWordList, closeWordList

        var title: String {
            switch self {
            case .register: "＋登録"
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
    private static let accessoryWidth: CGFloat = 68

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
        accessoryButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        accessoryButton.addAction(UIAction { [weak self] _ in
            guard let self, let accessory else { return }
            onAccessory?(accessory)
        }, for: .touchUpInside)
        addSubview(collection)
        addSubview(hintLabel)
        addSubview(accessoryButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 候補が多くてもすぐ押せるように、ボタンは右端に固定する。
        let (button, list) = bounds.divided(atDistance: accessoryButton.isHidden ? 0 : Self.accessoryWidth, from: .maxXEdge)
        accessoryButton.frame = button
        collection.frame = list
        hintLabel.frame = list.insetBy(dx: 14, dy: 0)
    }

    func show(_ candidates: [ConversionCandidate], selected: Int?, hint: String, accessory: Accessory?) {
        hintLabel.text = hint
        if accessory != self.accessory {
            self.accessory = accessory
            accessoryButton.isHidden = accessory == nil
            accessoryButton.setTitle(accessory?.title, for: .normal)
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
        }
        if let selected {
            collection.layoutIfNeeded()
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
        let width = CandidateCell.attributedText(candidates[indexPath.item], isSelected: false).size().width
        return CGSize(width: max(44, ceil(width) + 24), height: Self.height)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(indexPath.item)
    }
}

private final class CandidateCell: UICollectionViewCell {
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

    static func attributedText(_ candidate: ConversionCandidate, isSelected: Bool) -> NSAttributedString {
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
