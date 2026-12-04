import SwiftUI

@main
struct DialboxWatchApp: App {
    @StateObject private var store = FaceStore()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(store)
        }
    }
}
