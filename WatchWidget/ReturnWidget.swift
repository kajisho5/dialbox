import SwiftUI
import WidgetKit

/// 純正の文字盤に置く「DIALBOX に戻る」ボタン。押すとアプリが開く（中身は変わらないので更新はしない）
struct ReturnEntry: TimelineEntry {
    let date: Date
}

struct ReturnProvider: TimelineProvider {
    func placeholder(in context: Context) -> ReturnEntry { ReturnEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (ReturnEntry) -> Void) { completion(ReturnEntry(date: Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ReturnEntry>) -> Void) {
        completion(Timeline(entries: [ReturnEntry(date: Date())], policy: .never))
    }
}

struct ReturnView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .accessoryInline {
                Text("DIALBOX")
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "clock.fill")
                        .font(.title3)
                }
            }
        }
        .containerBackground(.clear, for: .widget)
        .accessibilityLabel(Text("DIALBOX に戻る"))
    }
}

@main
struct ReturnWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ReturnToDialbox", provider: ReturnProvider()) { _ in
            ReturnView()
        }
        .configurationDisplayName("DIALBOX に戻る")
        .description("押すと DIALBOX の文字盤に戻ります。")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}
