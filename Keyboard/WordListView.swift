import SkkishCore
import UIKit

/// 登録した単語の一覧。キーの代わりに表示し、行ごとに削除できる。
final class WordListView: UIView, UITableViewDataSource, UITableViewDelegate {
    var onDelete: ((RegisteredWord) -> Void)?

    private var words: [RegisteredWord] = []
    private let table = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.rowHeight = 48
        // スワイプを知らなくても消せるように、削除の印を常に出す。印を押すと確認の「削除」が出る。
        table.isEditing = true
        emptyLabel.text = "登録した単語はありません"
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.textAlignment = .center
        table.backgroundView = emptyLabel
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.frame = bounds
        addSubview(table)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ words: [RegisteredWord]) {
        self.words = words
        emptyLabel.isHidden = !words.isEmpty
        table.reloadData()
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { words.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "word") ?? UITableViewCell(style: .value1, reuseIdentifier: "word")
        let word = words[indexPath.row]
        var content = UIListContentConfiguration.valueCell()
        content.text = word.displayWord
        content.secondaryText = word.displayReading
        cell.contentConfiguration = content
        cell.backgroundColor = .clear
        cell.accessibilityIdentifier = "word-\(word.displayWord)"
        return cell
    }

    func tableView(
        _ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath
    ) {
        guard editingStyle == .delete else { return }
        let word = words.remove(at: indexPath.row)
        tableView.deleteRows(at: [indexPath], with: .automatic)
        emptyLabel.isHidden = !words.isEmpty
        onDelete?(word)
    }

    func tableView(_ tableView: UITableView, titleForDeleteConfirmationButtonForRowAt indexPath: IndexPath) -> String? { "削除" }
}
