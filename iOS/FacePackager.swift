import CoreGraphics
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// .clock2 から読んだ文字盤を、Watch へ送る形にまとめる。
/// 元の画像は Watch の画面よりずっと大きい（実物で最大 1593×1940）ので、表示に要る大きさまで縮める。
enum FacePackager {
    /// 文字盤の基準サイズ 1 に対して持たせる画素数。Watch は 2 倍表示で、画面に合わせて少し拡大するぶんの余裕を足した
    static let pixelsPerPoint = 2.2

    static func package(_ parsed: ParsedFace) -> FacePackage {
        var assets = parsed.assets
        var document = parsed.document
        for layer in document.layers {
            guard let name = layer.asset, let data = assets[name], name.hasSuffix(".png") || name.hasSuffix(".jpg") else { continue }
            // コマ送り画像は横にコマ数ぶん並んでいる
            let columns = Double(layer.kind == .imageStrip ? max(1, layer.frames ?? 1) : 1)
            if let smaller = downscale(data, maxWidth: layer.width * pixelsPerPoint * columns,
                                       maxHeight: layer.height * pixelsPerPoint, jpeg: name.hasSuffix(".jpg")) {
                assets[name] = smaller
            }
        }
        // ファイルにフォントが入っていなくても、端末に同じ名前のフォントがあれば同じ見た目で描ける
        document.notes.removeAll { $0.kind == .missingFont && UIFont(name: $0.detail, size: 12) != nil }
        return FacePackage(document: document, assets: assets)
    }

    /// 枠より大きい画像だけ縮める。縮める必要が無い、または画像として読めない時は nil（元のまま使う）
    static func downscale(_ data: Data, maxWidth: Double, maxHeight: Double, jpeg: Bool) -> Data? {
        guard maxWidth > 0, maxHeight > 0,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0 else { return nil }
        let ratio = min(maxWidth / width, maxHeight / height)
        guard ratio < 1 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int((max(width, height) * ratio).rounded(.up)),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        let type = (jpeg ? UTType.jpeg : UTType.png).identifier as CFString
        guard let destination = CGImageDestinationCreateWithData(output, type, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary : nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
