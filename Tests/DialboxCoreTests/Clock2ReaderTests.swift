import XCTest
@testable import DialboxCore

final class Clock2ReaderTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: "clock2"))
        return try Data(contentsOf: url)
    }

    func testReadsCurrentSchema() throws {
        let face = try Clock2Reader.read(try fixture("northfield-v6"))
        XCTAssertEqual(face.document.name, "NORTHFIELD")
        XCTAssertEqual(face.document.canvasWidth, 199)
        XCTAssertEqual(face.document.canvasHeight, 242)
        XCTAssertNotNil(face.thumbnail)
        // 非表示・見出し・未対応（天気）の 3 つは並びに入らない
        XCTAssertEqual(face.document.layers.map(\.kind), [
            .image, .imageStrip, .date, .date, .text, .hand, .hand, .hand, .numberRing, .dataLabel, .dataRing, .moonIcon, .shape,
        ])
    }

    func testOlderSchemaAndReversedOrderGiveSameLayers() throws {
        let v6 = try Clock2Reader.read(try fixture("northfield-v6"))
        let v3 = try Clock2Reader.read(try fixture("northfield-v3"))
        XCTAssertEqual(v3.document.layers, v6.document.layers)
        XCTAssertNotNil(v3.thumbnail)
    }

    func testLayerDetails() throws {
        let layers = try Clock2Reader.read(try fixture("northfield-v6")).document.layers

        XCTAssertEqual(layers[1].frames, 8)
        XCTAssertEqual(layers[1].y, -22)
        XCTAssertEqual(layers[1].asset, "L1.png")

        XCTAssertEqual(layers[2].dateFormat, "dd")
        XCTAssertEqual(layers[2].font, FontSpec(name: "Northfield-Numbers", asset: "L2.ttf", size: 13, uppercase: false))
        XCTAssertEqual(layers[3].dateFormat, "EEEE")
        XCTAssertEqual(layers[3].font?.asset, nil)
        XCTAssertEqual(layers[3].font?.uppercase, true)

        XCTAssertEqual(layers[4].string, "N")
        XCTAssertEqual(layers[4].curve, 0.05)

        XCTAssertEqual(layers[5].hand, HandSpec(unit: .hour, isImage: true, vectorStyle: "rounded", smooth: true))
        XCTAssertEqual(layers[5].width, 221)
        // 分針は「1 分ごと」の指定。秒針の指定（なめらか）には引きずられない
        XCTAssertEqual(layers[6].hand, HandSpec(unit: .minute, isImage: false, vectorStyle: "rounded", smooth: false))
        XCTAssertEqual(layers[7].hand, HandSpec(unit: .second, isImage: false, vectorStyle: "classic", smooth: false))
        XCTAssertEqual(layers[7].colorHex, "#FF5A1FFF")
        XCTAssertNil(layers[7].asset)

        XCTAssertEqual(layers[8].ring, NumberRingSpec(count: 12, square: true, paddingScale: 0.8, itemScale: 1))
        XCTAssertEqual(layers[9].dataSource, .steps)
        // フォントの実データは日付の部品にだけ入っている。同じ名前なら使い回す
        XCTAssertEqual(layers[9].font?.asset, "L2.ttf")
        XCTAssertEqual(layers[10].dataSource, .battery)
        XCTAssertEqual(layers[10].rotation, 210)
        XCTAssertEqual(layers[10].arc?.sweep, 120)
        XCTAssertEqual(layers[10].arc?.thickness, 50)
        XCTAssertEqual(layers[12].shape?.type, "circle")
    }

    func testAssetsAreExtracted() throws {
        let face = try Clock2Reader.read(try fixture("northfield-v6"))
        XCTAssertEqual(Set(face.assets.keys), ["L0.png", "L1.png", "L2.ttf", "L6.png"])
        XCTAssertEqual([UInt8](try XCTUnwrap(face.assets["L0.png"]).prefix(4)), [0x89, 0x50, 0x4E, 0x47])
    }

    func testNotesRecordWhatCouldNotBeReproduced() throws {
        let notes = try Clock2Reader.read(try fixture("northfield-v6")).document.notes
        XCTAssertTrue(notes.contains(FaceNote(.unsupportedLayer, "天気")))
        // 同じフォント名は 1 回だけ記録する
        XCTAssertEqual(notes.filter { $0 == FaceNote(.missingFont, "Missing-Font") }.count, 1)
        XCTAssertFalse(notes.contains { $0.kind == .missingFont && $0.detail == "Northfield-Numbers" })
    }

    func testNeedsHealth() throws {
        XCTAssertTrue(try Clock2Reader.read(try fixture("northfield-v6")).document.needsHealth)
        let batteryOnly = FaceDocument(id: "a", name: "a", layers: [FaceLayer(kind: .dataLabel, width: 1, height: 1, dataSource: .battery)], notes: [])
        XCTAssertFalse(batteryOnly.needsHealth)
    }

    func testRejectsOtherFiles() throws {
        XCTAssertThrowsError(try Clock2Reader.read(try fixture("not-a-clock"))) { XCTAssertEqual($0 as? Clock2Error, .notClock2) }
        XCTAssertThrowsError(try Clock2Reader.read(Data())) { XCTAssertEqual($0 as? Clock2Error, .notClock2) }
        XCTAssertThrowsError(try Clock2Reader.read(try fixture("no-fullscreen"))) { XCTAssertEqual($0 as? Clock2Error, .noFullScreenFace) }
    }

    func testTruncatedFileDoesNotCrash() throws {
        let whole = try fixture("northfield-v6")
        for length in stride(from: 0, to: whole.count, by: 97) {
            XCTAssertThrowsError(try Clock2Reader.read(whole.prefix(length)))
        }
    }

    func testDocumentSurvivesJSONRoundTrip() throws {
        let document = try Clock2Reader.read(try fixture("northfield-v6")).document
        let back = try JSONDecoder().decode(FaceDocument.self, from: JSONEncoder().encode(document))
        XCTAssertEqual(back, document)
    }

    /// 手元の実物ファイルでの確認（リポには入れない）。DIALBOX_SAMPLES にフォルダを指定した時だけ動く。
    func testLocalSamplesIfPresent() throws {
        guard let dir = ProcessInfo.processInfo.environment["DIALBOX_SAMPLES"] else { throw XCTSkip("実物ファイルの指定なし") }
        let files = try FileManager.default.contentsOfDirectory(atPath: dir).filter { $0.hasSuffix(".clock2") }.sorted()
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let face = try Clock2Reader.read(try Data(contentsOf: URL(fileURLWithPath: dir).appendingPathComponent(file)))
            print("SAMPLE \(file): \(face.document.name) / 部品 \(face.document.layers.map(\.kind.rawValue)) / メモ \(face.document.notes.map { "\($0.kind.rawValue):\($0.detail)" })")
            XCTAssertFalse(face.document.layers.isEmpty)
            XCTAssertNotNil(face.thumbnail)
        }
    }
}
