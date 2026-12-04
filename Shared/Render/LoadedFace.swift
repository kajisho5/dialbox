import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// 描く準備が済んだ文字盤。画像をほどき、フォントを使える形にして持つ。
final class LoadedFace: Identifiable {
    let document: FaceDocument
    private(set) var images: [String: CGImage] = [:]
    /// コマ送り画像を 1 コマずつに切ったもの
    private(set) var stripFrames: [String: [CGImage]] = [:]
    private(set) var fontDescriptors: [String: CTFontDescriptor] = [:]
    /// ほどけなかった画像・フォントの保存名
    private(set) var brokenAssets: [String] = []

    var id: String { document.id }

    /// なめらかに動く秒針があるか（あれば 1 秒に何度も描き直す）
    let hasSmoothSecondHand: Bool
    let hasSecondHand: Bool

    init(package: FacePackage) {
        document = package.document
        let seconds = package.document.layers.compactMap { $0.hand }.filter { $0.unit == .second }
        hasSecondHand = !seconds.isEmpty
        hasSmoothSecondHand = seconds.contains { $0.smooth }

        for (name, data) in package.assets {
            if name.hasSuffix(".png") || name.hasSuffix(".jpg") {
                if let source = CGImageSourceCreateWithData(data as CFData, nil),
                   let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                    images[name] = image
                } else {
                    brokenAssets.append(name)
                }
            } else {
                let descriptors = CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor] ?? []
                if let first = descriptors.first { fontDescriptors[name] = first } else { brokenAssets.append(name) }
            }
        }
        for layer in package.document.layers where layer.kind == .imageStrip {
            guard let name = layer.asset, let strip = images[name] else { continue }
            let count = max(1, layer.frames ?? 1)
            let frameWidth = strip.width / count
            guard frameWidth > 0 else { continue }
            stripFrames[name] = (0..<count).compactMap {
                strip.cropping(to: CGRect(x: $0 * frameWidth, y: 0, width: frameWidth, height: strip.height))
            }
        }
    }
}

/// 文字盤に出す「いまの値」。取れていないものは nil（画面には -- と出す）
struct LiveValues: Equatable {
    /// 電池の残り（0〜1）
    var battery: Double?
    var steps: Double?
    var distanceMeters: Double?
    /// きょう使ったアクティブカロリー（kcal）
    var activeEnergy: Double?
    /// ムーブの目標（kcal）
    var activeEnergyGoal: Double?
}
