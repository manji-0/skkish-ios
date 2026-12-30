import SkkishCore
import UIKit

/// 候補の一覧。キーの代わりに表示し、候補行に収まらない候補もまとめて見せる。
final class CandidateListView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private static let columnWidth: CGFloat = 60
    private static let rowHeight: CGFloat = 48

    var onSelect: ((Int) -> Void)?

    private(set) var candidates: [ConversionCandidate] = []
    private var selected: Int?
    private var laidOutWidth: CGFloat = 0
    private let collection: UICollectionView

    override init(frame: CGRect) {
        let layout = LeadingFlowLayout()
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)
        collection.backgroundColor = .clear
        collection.alwaysBounceVertical = true
        collection.dataSource = self
        collection.delegate = self
        collection.register(CandidateCell.self, forCellWithReuseIdentifier: "candidate")
        collection.accessibilityIdentifier = "candidate-list"
        addSubview(collection)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        collection.frame = bounds
        if laidOutWidth != bounds.width {
            laidOutWidth = bounds.width
            collection.collectionViewLayout.invalidateLayout()
        }
    }

    func show(_ candidates: [ConversionCandidate], selected: Int?) {
        self.candidates = candidates
        self.selected = selected
        collection.reloadData()
        layoutIfNeeded()
        collection.contentOffset = .zero
        if let selected {
            collection.scrollToItem(at: IndexPath(item: selected, section: 0), at: .centeredVertically, animated: false)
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

    /// 縦の列がそろうように、幅を列の幅の倍数に切り上げる。
    func collectionView(
        _ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        let columns = max(1, (collectionView.bounds.width / Self.columnWidth).rounded(.down))
        let unit = (collectionView.bounds.width / columns).rounded(.down)
        let span = min(columns, (CandidateCell.width(of: candidates[indexPath.item]) / unit).rounded(.up))
        return CGSize(width: unit * span, height: Self.rowHeight)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(indexPath.item)
    }
}

/// 行の余りを項目の間に配らず、左に詰める。
private final class LeadingFlowLayout: UICollectionViewFlowLayout {
    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        let attributes = super.layoutAttributesForElements(in: rect)?.compactMap { $0.copy() as? UICollectionViewLayoutAttributes }
        var row: CGFloat?
        var x: CGFloat = 0
        for item in attributes?.sorted(by: { $0.indexPath < $1.indexPath }) ?? [] {
            if item.frame.minY != row { (row, x) = (item.frame.minY, 0) }
            item.frame.origin.x = x
            x = item.frame.maxX
        }
        return attributes
    }
}
