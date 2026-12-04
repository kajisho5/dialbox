import Foundation

public enum Clock2Error: Error, Equatable {
    /// Clockology の .clock2 ではない
    case notClock2
    /// 形は .clock2 だが中身が壊れている
    case broken(String)
    /// 全画面の文字盤が入っていない
    case noFullScreenFace
}

/// Clockology の .clock2 を読んで FaceDocument に直す。
///
/// 分かっている構造（実物 4 個、スキーマ番号 3 と 6 で確認）:
/// - 外側は NSKeyedArchiver のバイナリ plist。root は辞書で、
///   "faceSettingsData"（JSON）と "thumbnailImageData"（PNG か JPEG）を持つ。並び順は一定でない。
/// - JSON の complicationSettings のうち clkComplicatonFamily == 999 が全画面の文字盤。
/// - layerSettings が部品の並び（下から上）。画像とフォントは imageLayerSetting.imageData に Base64 で入る。
public enum Clock2Reader {
    static let fullScreenFamily = 999
    /// コマ送り画像のコマ数と、数字のリングの個数の上限。
    /// おかしな値のファイルで、描くたびに何億回も回って固まるのを防ぐ
    static let maxFrames = 64
    static let maxRingItems = 60

    public static func read(_ data: Data) throws -> ParsedFace {
        var reader = BinaryPlistReader(data: data)
        let plist: PlistValue
        do { plist = try reader.read() } catch { throw Clock2Error.notClock2 }
        guard let top = plist.dictValue,
              top["$archiver"]?.stringValue == "NSKeyedArchiver",
              let objects = top["$objects"]?.arrayValue,
              let rootIndex = top["$top"]?.dictValue?["root"]?.uidValue,
              rootIndex < objects.count,
              let root = objects[rootIndex].dictValue,
              let keys = root["NS.keys"]?.arrayValue,
              let values = root["NS.objects"]?.arrayValue,
              keys.count == values.count else {
            throw Clock2Error.notClock2
        }
        var entries = [String: PlistValue]()
        for (k, v) in zip(keys, values) {
            guard let ki = k.uidValue, let vi = v.uidValue, ki < objects.count, vi < objects.count,
                  let key = objects[ki].stringValue else { continue }
            entries[key] = objects[vi]
        }
        guard let settings = entries["faceSettingsData"]?.dataValue else { throw Clock2Error.notClock2 }
        let json: Any
        do { json = try JSONSerialization.jsonObject(with: settings) } catch {
            throw Clock2Error.broken("設定データを読めません")
        }
        guard let face = json as? [String: Any] else { throw Clock2Error.broken("設定データの形が違います") }
        var parsed = try convert(face)
        parsed.thumbnail = entries["thumbnailImageData"]?.dataValue
        return parsed
    }

    // MARK: - JSON から FaceDocument へ

    static func convert(_ face: [String: Any]) throws -> ParsedFace {
        let complications = face["complicationSettings"] as? [[String: Any]] ?? []
        guard let full = complications.first(where: { int($0["clkComplicatonFamily"]) == fullScreenFamily }),
              let rawLayers = full["layerSettings"] as? [[String: Any]] else {
            throw Clock2Error.noFullScreenFace
        }
        var layers = [FaceLayer]()
        var notes = [FaceNote]()
        var assets = [String: Data]()

        for (index, raw) in rawLayers.enumerated() {
            if bool(raw["isHidden"]) { continue }
            // isHeader は部品をまとめる見出し（グループ）で、絵は無い
            if bool(raw["isHeader"]) { continue }
            let type = raw["type"] as? String ?? ""
            var layer = FaceLayer(
                kind: .image,
                x: double(raw["xPos"]), y: double(raw["yPos"]),
                width: double(raw["width"]), height: double(raw["height"]),
                rotation: double(raw["rotAngle"]),
                alpha: raw["alpha"] == nil ? 1 : double(raw["alpha"]),
                colorHex: raw["colorHex"] as? String ?? "#FFFFFFFF",
                alignment: raw["alignment"] as? String ?? "center")
            let image = raw["imageLayerSetting"] as? [String: Any] ?? [:]
            let embedded = (image["imageData"] as? String).flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }

            func storeImage() -> Bool {
                guard let data = embedded, let ext = AssetKind.imageExtension(of: data) else {
                    notes.append(FaceNote(.brokenAsset, "画像（\(index + 1) 番目の部品）"))
                    return false
                }
                let name = "L\(index).\(ext)"
                assets[name] = data
                layer.asset = name
                return true
            }
            func fontSpec() -> FontSpec {
                let text = raw["textLayerSetting"] as? [String: Any] ?? [:]
                let name = text["fontName"] as? String ?? ""
                var asset: String?
                if let data = embedded, let ext = AssetKind.fontExtension(of: data) {
                    asset = "L\(index).\(ext)"
                    assets[asset!] = data
                } else if !name.isEmpty {
                    // 端末に同じ名前のフォントがあれば使えるが、ここでは分からないので記録しておく
                    if !notes.contains(FaceNote(.missingFont, name)) { notes.append(FaceNote(.missingFont, name)) }
                }
                return FontSpec(name: name, asset: asset,
                                size: text["ptSize"] == nil ? 20 : double(text["ptSize"]),
                                uppercase: (text["casingType"] as? String) == "uppercase")
            }

            switch type {
            case "image":
                guard storeImage() else { continue }
                layer.kind = .image

            case "imageStrip":
                let strip = raw["imageStripLayerSetting"] as? [String: Any] ?? [:]
                let window = strip["timeWindowType"] as? String ?? ""
                guard window == "moonPhase" else {
                    notes.append(FaceNote(.unsupportedLayer, "コマ送り画像（\(window)）")); continue
                }
                guard storeImage() else { continue }
                layer.kind = .imageStrip
                layer.frames = min(maxFrames, max(1, int(strip["framesForAnimation"])))

            case "hand":
                let hand = raw["handLayerSetting"] as? [String: Any] ?? [:]
                let unit: HandUnit
                switch hand["kind"] as? String ?? "" {
                case "twelveHours": unit = .hour
                case "minute": unit = .minute
                case "seconds": unit = .second
                case let other: notes.append(FaceNote(.unsupportedLayer, "針（\(other)）")); continue
                }
                let isImage = (hand["format"] as? String) == "image"
                if isImage { guard storeImage() else { continue } }
                // 針の動き方。秒針は「なめらか／1 秒ごと」、分針は「秒に合わせて少しずつ／1 分ごと」。
                // 時針はいつも少しずつ動かす。指定が無いファイル（古いスキーマ）は、少しずつ動く方にする
                let settingKey = unit == .minute ? "minuteHandLayerSetting" : "secondHandLayerSetting"
                let animation = (raw[settingKey] as? [String: Any])?["animationFormat"] as? String ?? "smooth"
                layer.kind = .hand
                layer.tint = isImage && bool(hand["useTint"] ?? image["useTint"])
                layer.hand = HandSpec(unit: unit, isImage: isImage,
                                      vectorStyle: hand["vectorStyle"] as? String ?? "rounded",
                                      smooth: unit == .hour || animation != "step")

            case "date":
                let date = raw["dateLayerSetting"] as? [String: Any] ?? [:]
                let formatType = date["formatType"] as? String ?? ""
                guard let pattern = DateFormats.pattern(for: formatType, custom: date["customFormat"] as? String ?? "") else {
                    notes.append(FaceNote(.unknownFormat, "日付の書式（\(formatType)）")); continue
                }
                layer.kind = .date
                layer.dateFormat = pattern
                layer.font = fontSpec()

            case "text":
                let string = raw["name"] as? String ?? ""
                if string.isEmpty { continue }
                let text = raw["textLayerSetting"] as? [String: Any] ?? [:]
                layer.kind = .text
                layer.string = string
                layer.font = fontSpec()
                if (text["effect"] as? String) == "curved" { layer.curve = double(text["effectModifier"]) }

            case "shape":
                let shape = raw["shapeLayerSetting"] as? [String: Any] ?? [:]
                let shapeType = shape["shapeType"] as? String ?? ""
                guard shapeType == "circle" else {
                    notes.append(FaceNote(.unsupportedLayer, "図形（\(shapeType)）")); continue
                }
                layer.kind = .shape
                layer.shape = ShapeSpec(type: shapeType, cornerRadius: double(shape["cornerRadius"]),
                                        outlineWidth: double(shape["outlineWidth"]),
                                        outlineHex: shape["outlineColorHex"] as? String ?? "#FFFFFFFF")

            case "icon":
                let icon = raw["iconLayerSetting"] as? [String: Any] ?? [:]
                guard bool(icon["isMoonPhase"]) else {
                    notes.append(FaceNote(.unsupportedLayer, "アイコン（\(icon["type"] as? String ?? "")）")); continue
                }
                layer.kind = .moonIcon

            case "itemRing":
                let ring = raw["ringLayerSetting"] as? [String: Any] ?? [:]
                let ringType = ring["type"] as? String ?? ""
                guard ringType == "numbers" else {
                    notes.append(FaceNote(.unsupportedLayer, "リング（\(ringType)）")); continue
                }
                layer.kind = .numberRing
                layer.font = fontSpec()
                layer.ring = NumberRingSpec(count: min(maxRingItems, max(1, int(ring["numItems"]))),
                                            square: (ring["renderShape"] as? String) == "square",
                                            paddingScale: ring["paddingScale"] == nil ? 1 : double(ring["paddingScale"]),
                                            itemScale: ring["itemScale"] == nil ? 1 : double(ring["itemScale"]))

            case "dataLabel":
                let label = raw["dataLabelLayerSetting"] as? [String: Any] ?? [:]
                let kind = label["kind"] as? String ?? ""
                guard let source = Self.dataSource(kind) else {
                    notes.append(FaceNote(.unsupportedLayer, "数値の表示（\(kind)）")); continue
                }
                layer.kind = .dataLabel
                layer.dataSource = source
                layer.font = fontSpec()

            case "dataRing":
                let ring = raw["dataRingLayerSetting"] as? [String: Any] ?? [:]
                let format = ring["format"] as? String ?? ""
                guard let source = Self.dataSource(format) else {
                    notes.append(FaceNote(.unsupportedLayer, "数値のリング（\(format)）")); continue
                }
                layer.kind = .dataRing
                layer.dataSource = source
                layer.arc = ArcSpec(sweep: ring["endAngle"] == nil ? 360 : double(ring["endAngle"]),
                                    thickness: double(ring["thickness"]),
                                    startHex: ring["startColorHex"] as? String ?? "#FFFFFFFF",
                                    endHex: ring["endColorHex"] as? String ?? "#FFFFFFFF",
                                    backgroundHex: ring["backgroundColorHex"] as? String ?? "#00000000",
                                    rounded: (ring["style"] as? String) == "rounded")

            default:
                notes.append(FaceNote(.unsupportedLayer, LayerNames.japanese(type)))
                continue
            }
            layers.append(layer)
        }

        // 同じ名前のフォントが別の部品に入っていれば、それを使い回す（実物で、片方の部品にだけ入っている例があった）
        var fontAssets = [String: String]()
        for layer in layers {
            if let font = layer.font, let asset = font.asset, !font.name.isEmpty { fontAssets[font.name] = asset }
        }
        for i in layers.indices {
            if let font = layers[i].font, font.asset == nil, let shared = fontAssets[font.name] {
                layers[i].font?.asset = shared
            }
        }
        notes.removeAll { $0.kind == .missingFont && fontAssets[$0.detail] != nil }

        let document = FaceDocument(
            id: face["id"] as? String ?? UUID().uuidString,
            name: face["name"] as? String ?? "名前なし",
            layers: layers, notes: notes)
        return ParsedFace(document: document, assets: assets, thumbnail: nil)
    }

    static func dataSource(_ name: String) -> DataSource? {
        switch name {
        case "battery": return .battery
        case "stepCount": return .steps
        case "distanceWalkingRunning": return .distance
        case "activeEnergyBurned", "energyBurned": return .activeEnergy
        default: return nil
        }
    }

    // JSON の数は Int にも Double にもなるので、どちらでも受ける
    static func double(_ value: Any?) -> Double {
        if let n = value as? NSNumber { return n.doubleValue }
        return 0
    }
    static func int(_ value: Any?) -> Int {
        if let n = value as? NSNumber { return n.intValue }
        return 0
    }
    static func bool(_ value: Any?) -> Bool {
        if let n = value as? NSNumber { return n.boolValue }
        return false
    }
}

/// 中身の先頭の数バイトで、画像かフォントかを見分ける
enum AssetKind {
    static func imageExtension(of data: Data) -> String? {
        let head = [UInt8](data.prefix(4))
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if head.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        return nil
    }
    static func fontExtension(of data: Data) -> String? {
        let head = [UInt8](data.prefix(4))
        if head == [0x00, 0x01, 0x00, 0x00] || head == Array("true".utf8) { return "ttf" }
        if head == Array("OTTO".utf8) { return "otf" }
        if head == Array("ttcf".utf8) { return "ttc" }
        return nil
    }
}

enum DateFormats {
    /// Clockology の書式名を、Unicode の日付パターンに直す。
    /// 実物で確かめたものだけを入れる（DD=2 桁の日、DDAuto=日、DL=曜日）。
    static func pattern(for formatType: String, custom: String) -> String? {
        switch formatType {
        case "DD": return "dd"
        case "DDAuto": return "d"
        case "DL": return "EEEE"
        default: return nil
        }
    }
}

enum LayerNames {
    static func japanese(_ type: String) -> String {
        switch type {
        case "time": return "時刻"
        case "weather": return "天気"
        case "chart": return "グラフ"
        case "calendar": return "カレンダー"
        case "event": return "予定"
        case "countdown": return "カウントダウン"
        case "video": return "動画"
        case "homeKit": return "HomeKit"
        case "button": return "ボタン"
        case "dataBar": return "数値のバー"
        case "": return "種類の分からない部品"
        default: return type
        }
    }
}
