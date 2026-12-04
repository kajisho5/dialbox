import SwiftUI

@main
struct DialboxApp: App {
    @StateObject private var library = FaceLibrary()

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(library)
                // ファイルアプリや共有メニューの「DIALBOX で開く」から届いたファイル
                .onOpenURL { library.importFile(at: $0) }
        }
    }
}
