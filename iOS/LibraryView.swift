import SwiftUI
import UniformTypeIdentifiers

/// 取り込んだ文字盤の一覧（デザイン案 B：状態が分かる一覧）
struct LibraryView: View {
    @EnvironmentObject private var library: FaceLibrary
    @State private var importing = false
    @State private var showingHowTo = false
    @State private var showingFonts = false

    var body: some View {
        NavigationStack {
            Group {
                if library.items.isEmpty {
                    EmptyLibraryView { importing = true }
                } else {
                    List {
                        if let notice = watchNotice {
                            Text(notice)
                                .font(.footnote)
                                .foregroundStyle(Theme.caution)
                                .listRowBackground(Theme.background)
                        }
                        ForEach(library.items) { item in
                            NavigationLink(value: item.id) { FaceRow(item: item) }
                                .listRowBackground(Theme.background)
                                .listRowSeparatorTint(Theme.line)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .background(Theme.background)
            .scrollContentBackground(.hidden)
            .navigationTitle("文字盤")
            .navigationDestination(for: String.self) { FaceDetailView(id: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("使い方") { showingHowTo = true }
                        Button("フォント") { showingFonts = true }
                    } label: {
                        Label("メニュー", systemImage: "ellipsis.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { importing = true } label: { Label("取り込む", systemImage: "plus") }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): urls.forEach { library.importFile(at: $0) }
                case .failure(let error): library.post("ファイルを開けません", error.localizedDescription)
                }
            }
            .sheet(isPresented: $showingHowTo) { HowToView() }
            .sheet(isPresented: $showingFonts) { FontListView().environmentObject(library) }
            .alert(item: $library.message) { message in
                Alert(title: Text(message.title), message: Text(message.detail), dismissButton: .default(Text("OK")))
            }
            // お知らせを閉じたら、順番待ちの次のお知らせを出す
            .onChange(of: library.message?.id) { _, current in
                if current == nil { library.showNextMessage() }
            }
            .overlay(alignment: .bottom) {
                if library.importing > 0 {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("取り込み中…")
                            .font(.subheadline)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Theme.line)
                    .padding(.bottom, 24)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }

    private var watchNotice: String? {
        switch library.watchLink {
        case .checking, .ready: return nil
        case .unsupported: return "この端末は Apple Watch とのやりとりに対応していません。"
        case .noWatch: return "ペアリングした Apple Watch が見つかりません。"
        case .appNotInstalled: return "Watch に DIALBOX が入っていません。iPhone の Watch アプリ →「利用可能な App」から入れてください。"
        }
    }
}

private struct FaceRow: View {
    @EnvironmentObject private var library: FaceLibrary
    let item: LibraryItem

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let face = library.face(for: item.id) {
                    FaceCanvas(face: face, date: Self.sampleDate)
                } else {
                    Rectangle().fill(.black)
                }
            }
            .frame(width: 56, height: 68)
            .overlay(Rectangle().stroke(Theme.line, lineWidth: 1))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                Text(statusText)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(statusColor)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    /// 一覧の小さな絵は、針が重ならない 10 時 9 分で止めて描く
    static let sampleDate: Date = {
        var components = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        components.hour = 10; components.minute = 9; components.second = 30
        return Calendar.current.date(from: components) ?? Date()
    }()

    private var summary: String {
        let unsupported = item.unsupported.count
        return "部品 \(item.layerCount)・" + (unsupported == 0 ? "すべて対応" : "未対応 \(unsupported)")
    }
    private var statusText: String {
        switch item.status {
        case .sent: return "Watch に送信済み"
        case .waiting: return "送信待ち"
        case .failed: return "送信に失敗"
        }
    }
    private var statusColor: Color {
        switch item.status {
        case .sent: return Theme.good
        case .waiting: return Theme.caution
        case .failed: return .red
        }
    }
}

private struct EmptyLibraryView: View {
    let importAction: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text("文字盤がまだありません")
                .font(.title3.weight(.semibold))
            Text("Clockology の .clock2 ファイルを取り込むと、Apple Watch に送って表示できます。フォント（.otf / .ttf）も同じ所から取り込めます。ファイルアプリで .clock2 を長押し →「共有」→「DIALBOX」でも取り込めます。")
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
            Button(action: importAction) {
                Text("ファイルをえらぶ")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Theme.accent)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
