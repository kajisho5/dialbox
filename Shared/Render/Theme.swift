import SwiftUI

enum Theme {
    static let accent = Color(hex: "#FF5A1FFF")
    static let background = Color(hex: "#0C0C0DFF")
    static let line = Color(hex: "#2A2A2CFF")
    static let secondary = Color(hex: "#B8B8B4FF")
    static let good = Color(hex: "#8FBF9AFF")
    static let caution = Color(hex: "#D9B44AFF")
    /// 文字盤の基準の縦横比（199:242）
    static let faceAspect: CGFloat = 199.0 / 242.0
}

/// iPhone と Watch で共通の、やりとりの決まり
enum Wire {
    /// 文字盤ファイルの拡張子
    static let fileExtension = "dialface"
    /// 送るファイルに付ける情報の名前
    static let idKey = "id"
    /// 「この文字盤を消して」の連絡に使う名前
    static let removeKey = "remove"
}
