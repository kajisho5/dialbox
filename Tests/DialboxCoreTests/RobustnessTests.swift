import XCTest
@testable import DialboxCore

/// 壊れたファイルやおかしな値でも、アプリが落ちたり固まったりしないことの確認。
/// （Swift は配列の範囲外や数のあふれで即座に落ちるので、落ちずに終わること自体が合格の条件）
final class RobustnessTests: XCTestCase {
    /// 毎回同じ結果になる乱数（試験をやり直しても同じ壊し方になるように）
    private struct Random {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: "clock2")))
    }

    private func sources() throws -> [Data] {
        var list = [try fixture("northfield-v6"), try fixture("northfield-v3")]
        if let dir = ProcessInfo.processInfo.environment["DIALBOX_SAMPLES"] {
            for file in try FileManager.default.contentsOfDirectory(atPath: dir).filter({ $0.hasSuffix(".clock2") }).sorted() {
                list.append(try Data(contentsOf: URL(fileURLWithPath: dir).appendingPathComponent(file)))
            }
        }
        return list
    }

    func testRandomlyDamagedFilesDoNotCrash() throws {
        var random = Random(state: 20261205)
        var readable = 0, rejected = 0
        for source in try sources() {
            let rounds = source.count > 100_000 ? 60 : 3000   // 大きい実物は 1 回が重いので回数を減らす
            for _ in 0..<rounds {
                var bytes = [UInt8](source)
                // 末尾の 32 バイト（目次の場所などが書いてある）と先頭付近を特に壊す
                for _ in 0..<(1 + Int(random.next() % 6)) {
                    let zone = random.next() % 3
                    let index: Int
                    switch zone {
                    case 0: index = bytes.count - 1 - Int(random.next() % 40)
                    case 1: index = Int(random.next() % 400) % bytes.count
                    default: index = Int(random.next() % UInt64(bytes.count))
                    }
                    bytes[index] = UInt8(truncatingIfNeeded: random.next())
                }
                do { _ = try Clock2Reader.read(Data(bytes)); readable += 1 } catch { rejected += 1 }
            }
        }
        print("DAMAGED: 読めた \(readable) / 断った \(rejected)")
        XCTAssertGreaterThan(rejected, 0)
    }

    /// 同じ部品を 2 回ずつ指す配列を 40 段重ねた形（素直に読むと 2 の 40 乗回たどることになる）を渡しても、すぐに断ること
    func testFanOutPlistIsRejectedQuickly() {
        let levels = 40
        var bytes = [UInt8]("bplist00".utf8)
        var offsets: [UInt8] = []
        for level in 0..<levels {
            offsets.append(UInt8(bytes.count))
            if level == levels - 1 {
                bytes.append(0xA0)                                   // 最後の段は空の配列
            } else {
                bytes.append(contentsOf: [0xA2, UInt8(level + 1), UInt8(level + 1)])   // 次の段を 2 回指す
            }
        }
        let tableOffset = bytes.count
        bytes.append(contentsOf: offsets)
        bytes.append(contentsOf: [0, 0, 0, 0, 0, 0, 1, 1])               // 場所の幅 1、参照の幅 1
        bytes.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, UInt8(levels)])   // 部品の数
        bytes.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, 0])               // 先頭の部品 0
        bytes.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, UInt8(tableOffset)])
        let start = Date()
        XCTAssertThrowsError(try Clock2Reader.read(Data(bytes)))
        XCTAssertLessThan(Date().timeIntervalSince(start), 2, "読むのに時間がかかりすぎる")
    }

    /// 数がおかしい設定（コマ数や数字の個数が極端）でも、描く側が固まらない値に収まること
    func testExtremeNumbersAreClamped() throws {
        func layer(_ type: String, _ extra: [String: Any]) -> [String: Any] {
            var base: [String: Any] = ["type": type, "name": type, "xPos": 1e300, "yPos": -1e300, "width": 1e300, "height": -5,
                                       "rotAngle": 1e300, "alpha": 99, "colorHex": "zzz"]
            base.merge(extra) { _, new in new }
            return base
        }
        let png = "iVBORw0KGgo="   // PNG の目印だけ（中身なし）
        let face: [String: Any] = ["id": "x", "name": "x", "complicationSettings": [[
            "clkComplicatonFamily": 999,
            "layerSettings": [
                layer("imageStrip", ["imageLayerSetting": ["imageData": png],
                                     "imageStripLayerSetting": ["timeWindowType": "moonPhase", "framesForAnimation": 4_000_000_000_000_000_000 as Int64]]),
                layer("itemRing", ["ringLayerSetting": ["type": "numbers", "numItems": 2_000_000_000, "paddingScale": 0, "itemScale": 1e300]]),
                layer("itemRing", ["ringLayerSetting": ["type": "numbers", "numItems": -7]]),
                layer("dataRing", ["dataRingLayerSetting": ["format": "battery", "endAngle": 1e300, "thickness": -1e300]]),
            ],
        ]]]
        let layers = try Clock2Reader.convert(face).document.layers
        XCTAssertEqual(layers.count, 4)
        XCTAssertLessThanOrEqual(try XCTUnwrap(layers[0].frames), Clock2Reader.maxFrames)
        XCTAssertLessThanOrEqual(try XCTUnwrap(layers[1].ring).count, Clock2Reader.maxRingItems)
        XCTAssertEqual(layers[2].ring?.count, 1)
        // 月のコマ番号の計算が、極端なコマ数でも落ちない
        XCTAssertEqual(ClockMath.moonFrame(Date(), frames: Int.max) >= 0, true)
    }
}
