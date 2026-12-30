import Foundation
import Observation
import SkkishCore
import SwiftUI

/// SKK-JISYO.LはGPLで配布されているため、アプリには同梱せず、利用者の操作で配布元から取得する。
@MainActor @Observable
final class DictionaryInstaller {
    enum Status: Equatable {
        case missing
        case installing
        case installed(Date)
    }

    static let source = URL(string: "https://raw.githubusercontent.com/skk-dev/dict/master/SKK-JISYO.L")!

    private(set) var status: Status
    private(set) var errorMessage: String?
    private let store = DictionaryStore.shared()

    init() {
        status = store?.installedDate.map(Status.installed) ?? .missing
    }

    func install() async {
        guard status != .installing else { return }
        guard let store else {
            errorMessage = "App Groupが設定されていないため、辞書を保存できません。"
            return
        }
        status = .installing
        errorMessage = nil
        do {
            let (data, response) = try await URLSession.shared.data(from: Self.source)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            try await Task.detached { try store.install(data) }.value
        } catch {
            errorMessage = "辞書を用意できませんでした。\(error.localizedDescription)"
        }
        status = store.installedDate.map(Status.installed) ?? .missing
    }
}

struct DictionarySection: View {
    let installer: DictionaryInstaller

    var body: some View {
        Section {
            switch installer.status {
            case .missing:
                button("辞書をダウンロード")
            case .installing:
                LabeledContent("準備しています…") { ProgressView() }
            case .installed(let date):
                LabeledContent("SKK-JISYO.L", value: date.formatted(date: .numeric, time: .shortened))
                button("辞書を更新")
            }
            if let message = installer.errorMessage {
                Text(message).foregroundStyle(.red)
            }
        } header: {
            Text("SKK辞書")
        } footer: {
            Text("日本語モードの変換に使う辞書（約4.5MB）をSKK辞書プロジェクトのGitHubリポジトリから取得します。辞書はGPL バージョン2以降で配布されています。")
        }
    }

    private func button(_ title: String) -> some View {
        Button(title) { Task { await installer.install() } }
    }
}
