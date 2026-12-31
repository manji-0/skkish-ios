import SkkishCore
import SwiftUI

/// 実際のキーボードで打ちながら、いまの設定での使い方を覚える画面。
struct TutorialView: View {
    let settings: KeyboardSettings
    let installer: DictionaryInstaller

    @State private var index: Int?
    @State private var isCorrect = false
    @Environment(\.dismiss) private var dismiss

    private var lessons: [TutorialLesson] { TutorialLesson.lessons(for: settings) }

    var body: some View {
        Group {
            if let index { practice(lessons[index], at: index) } else { preparation }
        }
        .navigationTitle("使い方の練習")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var preparation: some View {
        Form {
            Section("キーボードを追加する") {
                Text("設定 ＞ 一般 ＞ キーボード ＞ キーボード ＞ 新しいキーボードを追加 で「Skkish」を選びます。追加済みなら、この手順は不要です。")
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("設定アプリを開く", destination: url)
                }
            }
            Section("Skkishに切り替える") {
                Text("ほかのキーボードが出たら、地球儀キーを長押しして「Skkish」を選びます。")
            }
            if settings.mode == .skk { DictionarySection(installer: installer) }
        }
        .safeAreaInset(edge: .bottom) {
            Button { index = 0 } label: { Text("練習を始める").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding()
        }
    }

    private func practice(_ lesson: TutorialLesson, at index: Int) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(lesson.title).font(.title3.bold())
                    Spacer()
                    Text("\(index + 1) / \(lessons.count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                Text(lesson.instruction).font(.subheadline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 6)], alignment: .leading, spacing: 8) {
                    ForEach(Array(lesson.strokes.enumerated()), id: \.offset) { StrokeView(stroke: $0.element) }
                }
                if let tip = lesson.tip {
                    Text(tip).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) { answer(lesson, at: index) }
    }

    /// キーボードのすぐ上に置き、課題が長くても隠れないようにする。
    private func answer(_ lesson: TutorialLesson, at index: Int) -> some View {
        HStack(spacing: 12) {
            PracticeField(lesson: lesson, isCorrect: $isCorrect)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .background(Color(.secondarySystemBackground), in: .capsule)
            if isCorrect {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
                    .accessibilityLabel("できました")
                    .accessibilityIdentifier("tutorial-correct")
            }
            next(at: index)
        }
        .frame(maxWidth: 640)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    @ViewBuilder
    private func next(at index: Int) -> some View {
        let isLast = index + 1 == lessons.count
        let button = Button(isLast ? "終わる" : isCorrect ? "次へ" : "とばす") {
            if isLast { dismiss() } else { self.index = index + 1 }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .accessibilityIdentifier("tutorial-next")
        if isCorrect {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered).tint(.primary)
        }
    }
}

private struct StrokeView: View {
    let stroke: TutorialStroke

    var body: some View {
        VStack(spacing: 3) {
            // 全角の濁点は余白が大きいので、キーボードの表示と同じく左右に振り分ける。
            Text(stroke.key == "小゛゜" ? "ﾞ小ﾟ" : stroke.key)
                .font(.body)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 8))
            // フリックしないキーでも場所を空け、キーの高さをそろえる。
            Label(stroke.output ?? " ", systemImage: stroke.flick?.symbol ?? "arrow.up")
                .labelStyle(FlickLabelStyle())
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(.secondary)
                .opacity(stroke.flick == nil ? 0 : 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stroke.flick.map { "\(stroke.key)を\($0.name)へ、\(stroke.output ?? "")" } ?? stroke.key)
    }
}

private struct FlickLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon
            configuration.title
        }
    }
}

private extension FlickDirection {
    var symbol: String {
        switch self {
        case .left: "arrow.left"
        case .up: "arrow.up"
        case .right: "arrow.right"
        case .down: "arrow.down"
        }
    }

    var name: String {
        switch self {
        case .left: "左"
        case .up: "上"
        case .right: "右"
        case .down: "下"
        }
    }
}

/// 変換中の文字を区別できるよう、`TextField`ではなく`UITextField`を使う。
private struct PracticeField: UIViewRepresentable {
    let lesson: TutorialLesson
    @Binding var isCorrect: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.font = .preferredFont(forTextStyle: .title3)
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.accessibilityIdentifier = "tutorial-field"
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        Task { field.becomeFirstResponder() }
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.isCorrect = $isCorrect
        guard coordinator.lesson != lesson else { return }
        coordinator.lesson = lesson
        field.unmarkText()
        field.text = lesson.initialText
        field.placeholder = "「\(lesson.goal)」と入力"
        Task { isCorrect = false }
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var lesson: TutorialLesson?
        var isCorrect: Binding<Bool>?

        @objc func changed(_ field: UITextField) {
            isCorrect?.wrappedValue = field.markedTextRange == nil && field.text == lesson?.goal
        }

        /// 改行キーでキーボードを閉じない。
        func textFieldShouldReturn(_ textField: UITextField) -> Bool { false }
    }
}
