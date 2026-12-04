import Foundation

/// 利用者があとから取り込んだフォント 1 つ。
/// 文字盤ファイルにフォントが入っていない時に、名前が合うものをここから補う。
public struct UserFont: Equatable, Sendable {
    /// このフォントを指す名前（比べやすい形に直したもの）。PostScript 名、ファミリー名、ファミリー名＋スタイル名など
    public var keys: Set<String>
    /// "otf" か "ttf"
    public var fileExtension: String
    public var data: Data

    public init(names: [String], fileExtension: String, data: Data) {
        self.keys = Set(names.map(FontNames.normalize).filter { !$0.isEmpty })
        self.fileExtension = fileExtension
        self.data = data
    }

    public func matches(_ requested: String) -> Bool {
        let key = FontNames.normalize(requested)
        return !key.isEmpty && keys.contains(key)
    }
}

public enum FontNames {
    /// 名前を比べやすい形に直す：小文字にして、英数字以外（空白・ハイフン・下線など）を取りのぞく。
    /// 例: "Azonix Regular" / "Azonix-Regular" / "AzonixRegular" はどれも "azonixregular"
    public static func normalize(_ name: String) -> String {
        String(name.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
}

extension FacePackage {
    /// フォントが入っていない文字に、名前の合う取り込み済みフォントを当てる。
    /// - Returns: 当てたフォントの名前（文字盤ファイルに書かれていた名前）。1 つも無ければ空
    @discardableResult
    public mutating func apply(fonts: [UserFont]) -> [String] {
        var applied: [String] = []
        for index in document.layers.indices {
            guard let font = document.layers[index].font, font.asset == nil, !font.name.isEmpty,
                  let match = fonts.first(where: { $0.matches(font.name) }) else { continue }
            let assetName = "F-\(FontNames.normalize(font.name)).\(match.fileExtension)"
            assets[assetName] = match.data
            document.layers[index].font?.asset = assetName
            if !applied.contains(font.name) { applied.append(font.name) }
        }
        document.notes.removeAll { $0.kind == .missingFont && applied.contains($0.detail) }
        return applied
    }
}
