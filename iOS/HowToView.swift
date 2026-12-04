import SwiftUI

/// 使い方：Apple の決まりで自動にはできない設定を、手順で案内する
struct HowToView: View {
    @Environment(\.dismiss) private var dismiss

    private let steps: [(String, String)] = [
        ("文字盤を取り込む", "右上の「＋」から .clock2 ファイルをえらびます。取り込むと自動で Watch に送ります。"),
        ("Watch で DIALBOX を開く", "アプリを開いている間、文字盤として表示されます。長押しすると、ほかの文字盤に切り替えられます。"),
        ("なるべく長く出しておく", "Watch の「設定」→「一般」→「時計に戻る」→ 下の一覧から「DIALBOX」→「カスタム」→「1時間後」をえらびます。"),
        ("1 時間たつと純正の文字盤に戻ります", "これは Apple Watch の決まりで、アプリからは変えられません。"),
        ("すぐ戻れるようにする", "純正の文字盤を長押し →「編集」→ コンプリケーションに「DIALBOX に戻る」を置くと、1 回押すだけで戻れます。"),
        ("90 日ごとの更新", "TestFlight で配っているアプリは 90 日で使えなくなります。TestFlight アプリで「自動アップデート」をオンにしておいてください。"),
    ]

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(step.0).font(.headline)
                            Text(step.1).font(.subheadline).foregroundStyle(Theme.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Theme.background)
                    .listRowSeparatorTint(Theme.line)
                }
            }
            .listStyle(.plain)
            .background(Theme.background)
            .scrollContentBackground(.hidden)
            .navigationTitle("使い方")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }
}
