import SwiftUI

/// 文字盤 1 つの詳細：動くプレビュー、再現できなかった所、送り直し、削除
struct FaceDetailView: View {
    @EnvironmentObject private var library: FaceLibrary
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var confirmingDelete = false

    var body: some View {
        ScrollView {
            if let item = library.items.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 20) {
                    Group {
                        if let face = library.face(for: id) {
                            LiveFaceView(face: face)
                        } else {
                            Text("プレビューを作れません")
                                .foregroundStyle(Theme.secondary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .aspectRatio(Theme.faceAspect, contentMode: .fit)
                    .frame(maxWidth: 260)
                    .overlay(Rectangle().stroke(Theme.line, lineWidth: 1))
                    .frame(maxWidth: .infinity)

                    Button { library.send(id) } label: {
                        Text(item.status == .sent ? "Watch に送り直す" : "Watch に送る")
                            .font(.headline)
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Theme.accent)
                    }

                    section("部品", ["\(item.layerCount) 個を表示しています"])
                    if !item.unsupported.isEmpty {
                        section("表示できない部品", item.unsupported)
                    }
                    if !item.substitutedFonts.isEmpty {
                        section("別のフォントで代用", item.substitutedFonts.map { "\($0)（ファイルに入っていないため、標準のフォントで表示）" }
                                + ["同じ名前のフォントファイル（.otf / .ttf）を一覧の「＋」から取り込むと、その書体で表示します。"])
                    }
                    if item.needsHealth {
                        section("ヘルスケア", ["歩数・距離・カロリーを出すために、Watch で読み取りの許可を求めます。iPhone のプレビューでは「--」と出ます。"])
                    }

                    Button(role: .destructive) { confirmingDelete = true } label: {
                        Text("この文字盤を消す")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .padding(20)
            }
        }
        .background(Theme.background)
        .navigationTitle(library.items.first { $0.id == id }?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("この文字盤を消しますか？", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("iPhone と Watch から消す", role: .destructive) {
                library.delete(id)
                dismiss()
            }
            Button("やめる", role: .cancel) {}
        } message: {
            Text("元の .clock2 ファイルは消えません。")
        }
    }

    private func section(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondary)
            ForEach(lines, id: \.self) { Text($0).font(.subheadline) }
        }
    }
}
