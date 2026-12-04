import SwiftUI

struct WatchRootView: View {
    @EnvironmentObject private var store: FaceStore
    @StateObject private var live = WatchValues()
    @State private var picking = false

    var body: some View {
        NavigationStack {
            Group {
                if let face = store.current {
                    if picking {
                        FacePicker(picking: $picking, healthProblem: live.healthProblem)
                    } else {
                        LiveFaceView(face: face, values: live.values)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onLongPressGesture(minimumDuration: 0.5) { picking = true }
                            .accessibilityHint(Text("長押しで文字盤をえらびます"))
                    }
                } else {
                    EmptyFaceView(problem: store.problem)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            // 右上に出るシステムの時刻を隠す（文字盤そのものが時計なので）。文字盤えらびの間は出したままにする。
            // 公開されている方法（toolbar と persistentSystemOverlays）では実機で消えなかったため、
            // SwiftUI の説明書に載っていない _statusBarHidden を使う。自分用の配布なので使えるが、
            // 将来の watchOS で効かなくなる可能性がある（https://developer.apple.com/forums/thread/858061）
            ._statusBarHidden(store.current != nil && !picking)
        }
        .persistentSystemOverlays(.hidden)
        .task(id: store.current?.id) {
            await live.run(needsHealth: store.current?.document.needsHealth ?? false)
        }
    }
}

/// 文字盤えらび（長押しで開く棚）。横にめくって、押して決める
private struct FacePicker: View {
    @EnvironmentObject private var store: FaceStore
    @Binding var picking: Bool
    let healthProblem: String?
    @State private var shownID: String = ""

    var body: some View {
        VStack(spacing: 2) {
            TabView(selection: $shownID) {
                ForEach(store.faces) { face in
                    Button {
                        store.select(face.id)
                        picking = false
                    } label: {
                        VStack(spacing: 4) {
                            FaceCanvas(face: face, date: Date())
                                .aspectRatio(Theme.faceAspect, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(face.id == store.current?.id ? Theme.accent : Theme.line, lineWidth: 2))
                            Text(face.document.name)
                                .font(.footnote)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 22)
                    }
                    .buttonStyle(.plain)
                    .tag(face.id)
                    .accessibilityLabel(Text("\(face.document.name) にする"))
                }
            }
            .tabViewStyle(.page)
            if let message = store.problem ?? healthProblem {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(Theme.caution)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            }
        }
        .onAppear { shownID = store.current?.id ?? "" }
    }
}

private struct EmptyFaceView: View {
    let problem: String?

    var body: some View {
        VStack(spacing: 6) {
            Text("文字盤がありません")
                .font(.headline)
            Text("iPhone の DIALBOX から送ってください")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
            if let problem {
                Text(problem)
                    .font(.caption2)
                    .foregroundStyle(Theme.caution)
                    .multilineTextAlignment(.center)
            }
        }
        .padding()
    }
}
