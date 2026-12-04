import CoreText
import SwiftUI

/// フォントのファイルから、名前を読み出す
enum FontInspector {
    /// - Returns: 画面に出す名前と、このフォントを指す名前の一覧。フォントとして読めなければ nil
    static func names(of data: Data) -> (display: String, all: [String])? {
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor],
              let descriptor = descriptors.first else { return nil }
        func attribute(_ key: CFString) -> String { CTFontDescriptorCopyAttribute(descriptor, key) as? String ?? "" }
        let postScript = attribute(kCTFontNameAttribute)
        let family = attribute(kCTFontFamilyNameAttribute)
        let style = attribute(kCTFontStyleNameAttribute)
        let display = attribute(kCTFontDisplayNameAttribute)
        // 文字盤ファイル側の書き方がまちまちなので、考えられる呼び名をすべて控える
        let all = [postScript, display, family + style, family].filter { !$0.isEmpty }
        guard let shown = [display, family, postScript].first(where: { !$0.isEmpty }) else { return nil }
        return (shown, all)
    }
}

/// 取り込んだフォントの一覧
struct FontListView: View {
    @EnvironmentObject private var library: FaceLibrary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if library.fonts.isEmpty {
                        Text("取り込んだフォントはありません")
                            .foregroundStyle(Theme.secondary)
                            .listRowBackground(Theme.background)
                    }
                    ForEach(library.fonts) { font in
                        Text(font.displayName)
                            .listRowBackground(Theme.background)
                            .listRowSeparatorTint(Theme.line)
                            .swipeActions {
                                Button("消す", role: .destructive) { library.deleteFont(font.id) }
                            }
                    }
                } footer: {
                    Text("文字盤ファイルにフォントが入っていない時、ここにある同じ名前のフォントで表示します。フォント（.otf / .ttf）は、文字盤の一覧の「＋」から取り込めます。消しても、すでにそのフォントで表示している文字盤は変わりません。")
                }
            }
            .listStyle(.plain)
            .background(Theme.background)
            .scrollContentBackground(.hidden)
            .navigationTitle("フォント")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }
}
