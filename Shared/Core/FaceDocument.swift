import Foundation

/// 文字盤 1 枚ぶんのデータ。iPhone で .clock2 から作り、Watch へはこの形（JSON）で送る。
public struct FaceDocument: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    /// 位置と大きさの基準になる画面サイズ（.clock2 は 199×242 が基準）
    public var canvasWidth: Double
    public var canvasHeight: Double
    /// 下から上の順
    public var layers: [FaceLayer]
    /// 同じ見た目にできなかった所の記録（未対応の部品、代用したフォントなど）
    public var notes: [FaceNote]

    public init(id: String, name: String, canvasWidth: Double = 199, canvasHeight: Double = 242,
                layers: [FaceLayer], notes: [FaceNote]) {
        self.id = id; self.name = name
        self.canvasWidth = canvasWidth; self.canvasHeight = canvasHeight
        self.layers = layers; self.notes = notes
    }

    /// ヘルスケアの読み取り許可が要る文字盤か
    public var needsHealth: Bool {
        layers.contains { $0.dataSource?.needsHealth == true }
    }
}

public struct FaceNote: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case unsupportedLayer   // 部品そのものを描けない
        case missingFont        // フォントがファイルに入っていない
        case unknownFormat      // 日付などの書式が分からない
        case brokenAsset        // 画像やフォントのデータが壊れている
    }
    public var kind: Kind
    public var detail: String
    public init(_ kind: Kind, _ detail: String) { self.kind = kind; self.detail = detail }
}

public enum LayerKind: String, Codable, Sendable {
    case image, imageStrip, hand, date, text, shape, moonIcon, numberRing, dataLabel, dataRing
}

public enum HandUnit: String, Codable, Sendable { case hour, minute, second }

public enum DataSource: String, Codable, Sendable {
    case battery, steps, distance, activeEnergy
    public var needsHealth: Bool { self != .battery }
}

public struct FontSpec: Codable, Equatable, Sendable {
    public var name: String
    /// ファイルに入っていたフォントの保存名。無ければ nil（端末にあるフォントか代用で描く）
    public var asset: String?
    public var size: Double
    public var uppercase: Bool
    public init(name: String, asset: String?, size: Double, uppercase: Bool) {
        self.name = name; self.asset = asset; self.size = size; self.uppercase = uppercase
    }
}

public struct HandSpec: Codable, Equatable, Sendable {
    public var unit: HandUnit
    /// true なら画像の針、false なら線で描く針
    public var isImage: Bool
    public var vectorStyle: String
    /// 少しずつ動かすか。秒針なら「なめらか」、分針なら「秒に合わせて進む」。false は秒針が 1 秒ごと、分針が 1 分ごと
    public var smooth: Bool
    public init(unit: HandUnit, isImage: Bool, vectorStyle: String, smooth: Bool) {
        self.unit = unit; self.isImage = isImage; self.vectorStyle = vectorStyle; self.smooth = smooth
    }
}

public struct ShapeSpec: Codable, Equatable, Sendable {
    public var type: String
    public var cornerRadius: Double
    public var outlineWidth: Double
    public var outlineHex: String
    public init(type: String, cornerRadius: Double, outlineWidth: Double, outlineHex: String) {
        self.type = type; self.cornerRadius = cornerRadius; self.outlineWidth = outlineWidth; self.outlineHex = outlineHex
    }
}

public struct NumberRingSpec: Codable, Equatable, Sendable {
    public var count: Int
    /// true なら四角い並び、false なら円い並び
    public var square: Bool
    public var paddingScale: Double
    public var itemScale: Double
    public init(count: Int, square: Bool, paddingScale: Double, itemScale: Double) {
        self.count = count; self.square = square; self.paddingScale = paddingScale; self.itemScale = itemScale
    }
}

public struct ArcSpec: Codable, Equatable, Sendable {
    /// 満タンの時に進む角度（度）
    public var sweep: Double
    public var thickness: Double
    public var startHex: String
    public var endHex: String
    public var backgroundHex: String
    public var rounded: Bool
    public init(sweep: Double, thickness: Double, startHex: String, endHex: String, backgroundHex: String, rounded: Bool) {
        self.sweep = sweep; self.thickness = thickness; self.startHex = startHex; self.endHex = endHex
        self.backgroundHex = backgroundHex; self.rounded = rounded
    }
}

public struct FaceLayer: Codable, Equatable, Sendable {
    public var kind: LayerKind
    /// 画面の中心を 0 とした位置（右と下がプラス）
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    /// 時計回りの角度（度）
    public var rotation: Double
    public var alpha: Double
    /// #RRGGBBAA
    public var colorHex: String
    /// leading / center / trailing
    public var alignment: String
    /// 画像の保存名（image / imageStrip / 画像の針）
    public var asset: String?
    /// 画像を colorHex で塗るか（画像の針だけで使う）
    public var tint: Bool
    public var hand: HandSpec?
    /// コマ送り画像のコマ数
    public var frames: Int?
    public var font: FontSpec?
    /// 日付の書式（Unicode の日付パターン。例 "dd"）
    public var dateFormat: String?
    /// 固定の文字
    public var string: String?
    /// 文字を弧に沿わせる強さ。0 は曲げない
    public var curve: Double
    public var shape: ShapeSpec?
    public var ring: NumberRingSpec?
    public var dataSource: DataSource?
    public var arc: ArcSpec?

    public init(kind: LayerKind, x: Double = 0, y: Double = 0, width: Double, height: Double,
                rotation: Double = 0, alpha: Double = 1, colorHex: String = "#FFFFFFFF",
                alignment: String = "center", asset: String? = nil, tint: Bool = false,
                hand: HandSpec? = nil, frames: Int? = nil, font: FontSpec? = nil,
                dateFormat: String? = nil, string: String? = nil, curve: Double = 0,
                shape: ShapeSpec? = nil, ring: NumberRingSpec? = nil,
                dataSource: DataSource? = nil, arc: ArcSpec? = nil) {
        self.kind = kind; self.x = x; self.y = y; self.width = width; self.height = height
        self.rotation = rotation; self.alpha = alpha; self.colorHex = colorHex; self.alignment = alignment
        self.asset = asset; self.tint = tint; self.hand = hand; self.frames = frames; self.font = font
        self.dateFormat = dateFormat; self.string = string; self.curve = curve; self.shape = shape
        self.ring = ring; self.dataSource = dataSource; self.arc = arc
    }
}

/// .clock2 を読んだ結果：文字盤データ、画像とフォントの実データ、サムネイル
public struct ParsedFace: Sendable {
    public var document: FaceDocument
    public var assets: [String: Data]
    public var thumbnail: Data?
    public init(document: FaceDocument, assets: [String: Data], thumbnail: Data?) {
        self.document = document; self.assets = assets; self.thumbnail = thumbnail
    }
}
