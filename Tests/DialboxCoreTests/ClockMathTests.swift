import XCTest
@testable import DialboxCore

final class ClockMathTests: XCTestCase {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c
    }
    private func date(_ h: Int, _ m: Int, _ s: Int, nano: Int = 0) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: h, minute: m, second: s, nanosecond: nano))!
    }

    func testHandAngles() {
        XCTAssertEqual(ClockMath.handAngle(.hour, date: date(0, 0, 0), calendar: utc), 0, accuracy: 1e-9)
        XCTAssertEqual(ClockMath.handAngle(.hour, date: date(3, 0, 0), calendar: utc), 90, accuracy: 1e-9)
        XCTAssertEqual(ClockMath.handAngle(.hour, date: date(15, 30, 0), calendar: utc), 105, accuracy: 1e-9)
        XCTAssertEqual(ClockMath.handAngle(.minute, date: date(10, 15, 30), calendar: utc), 93, accuracy: 1e-9)
        XCTAssertEqual(ClockMath.handAngle(.second, date: date(10, 9, 45), calendar: utc), 270, accuracy: 1e-9)
    }

    func testMinuteHandStep() {
        // 「1 分ごと」の分針は、秒が進んでも動かない
        XCTAssertEqual(ClockMath.handAngle(.minute, date: date(10, 15, 59), calendar: utc, smooth: false), 90, accuracy: 1e-9)
        XCTAssertEqual(ClockMath.handAngle(.minute, date: date(10, 16, 0), calendar: utc, smooth: false), 96, accuracy: 1e-9)
        // 時針は指定に関係なく少しずつ動く
        XCTAssertEqual(ClockMath.handAngle(.hour, date: date(3, 30, 0), calendar: utc, smooth: false), 105, accuracy: 1e-9)
    }

    func testSecondHandSmoothAndStep() {
        let half = date(10, 9, 21, nano: 500_000_000)
        XCTAssertEqual(ClockMath.handAngle(.second, date: half, calendar: utc, smooth: true), 129, accuracy: 1e-6)
        XCTAssertEqual(ClockMath.handAngle(.second, date: half, calendar: utc, smooth: false), 126, accuracy: 1e-6)
    }

    func testMoonPhaseAtKnownDates() {
        // 2000-01-06 18:14 UTC は新月（計算の基準）
        XCTAssertEqual(ClockMath.moonPhase(Date(timeIntervalSince1970: 947_182_440)), 0, accuracy: 1e-9)
        // 2024-04-08 18:21 UTC は新月（皆既日食の日）。簡易計算なので 0.02（約半日）までのずれを許す
        let eclipse = ClockMath.moonPhase(Date(timeIntervalSince1970: 1_712_600_460))
        XCTAssertTrue(eclipse < 0.02 || eclipse > 0.98, "新月のはずが \(eclipse)")
        // 2024-04-23 23:49 UTC は満月
        XCTAssertEqual(ClockMath.moonPhase(Date(timeIntervalSince1970: 1_713_916_140)), 0.5, accuracy: 0.02)
        // 基準より前の日付でも 0〜1 に収まる
        let before = ClockMath.moonPhase(Date(timeIntervalSince1970: 0))
        XCTAssertTrue(before >= 0 && before < 1)
    }

    func testMoonFrame() {
        XCTAssertEqual(ClockMath.moonFrame(Date(timeIntervalSince1970: 947_182_440), frames: 8), 0)
        XCTAssertEqual(ClockMath.moonFrame(Date(timeIntervalSince1970: 1_713_916_140), frames: 8), 4)
        XCTAssertEqual(ClockMath.moonFrame(Date(), frames: 0), 0)
        // 新月の直前は最後のコマではなく 0 番に丸まる
        XCTAssertEqual(ClockMath.moonFrame(Date(timeIntervalSince1970: 947_182_440 - 3600), frames: 8), 0)
    }

    func testFitScaleForSeries12() {
        // 46mm は 208×248。基準 199×242 を切らずに収める倍率は高さ側で決まる
        XCTAssertEqual(ClockMath.fitScale(canvasWidth: 199, canvasHeight: 242, screenWidth: 208, screenHeight: 248), 248.0 / 242.0, accuracy: 1e-9)
        XCTAssertEqual(ClockMath.fitScale(canvasWidth: 0, canvasHeight: 242, screenWidth: 208, screenHeight: 248), 1)
    }

    func testRingPositions() {
        let top = ClockMath.ringPosition(index: 0, count: 12, halfWidth: 80, halfHeight: 100, square: true)
        XCTAssertEqual(top.x, 0, accuracy: 1e-9); XCTAssertEqual(top.y, -100, accuracy: 1e-9)
        let right = ClockMath.ringPosition(index: 3, count: 12, halfWidth: 80, halfHeight: 100, square: true)
        XCTAssertEqual(right.x, 80, accuracy: 1e-9); XCTAssertEqual(right.y, 0, accuracy: 1e-6)
        // 1 時の位置は、四角なら上の辺に当たる
        let one = ClockMath.ringPosition(index: 1, count: 12, halfWidth: 80, halfHeight: 100, square: true)
        XCTAssertEqual(one.y, -100, accuracy: 1e-9); XCTAssertEqual(one.x, 100 * tan(Double.pi / 6), accuracy: 1e-9)
        let round = ClockMath.ringPosition(index: 3, count: 12, halfWidth: 80, halfHeight: 100, square: false)
        XCTAssertEqual(round.x, 80, accuracy: 1e-9)
    }

    func testRingLabelsAndSquareDial() {
        XCTAssertEqual((0..<12).map { ClockMath.ringLabel(index: $0, count: 12) }, ["12", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11"])
        XCTAssertEqual(ClockMath.ringLabel(index: 0, count: 0), "")
        XCTAssertEqual(ClockMath.squareDial12.count, 12)
        // 左右対称になっていること（1 時と 11 時、4 時と 8 時）
        XCTAssertEqual(ClockMath.squareDial12[1].x, -ClockMath.squareDial12[11].x)
        XCTAssertEqual(ClockMath.squareDial12[4].y, ClockMath.squareDial12[8].y)
    }

    func testProgress() {
        XCTAssertEqual(ClockMath.progress(value: 150, goal: 300), 0.5)
        XCTAssertEqual(ClockMath.progress(value: 900, goal: 300), 1)
        XCTAssertEqual(ClockMath.progress(value: -5, goal: 300), 0)
        XCTAssertEqual(ClockMath.progress(value: nil, goal: 300), 0)
        XCTAssertEqual(ClockMath.progress(value: 10, goal: 0), 0)
        XCTAssertEqual(ClockMath.progress(value: .nan, goal: 10), 0)
    }

    func testPackageRoundTrip() throws {
        let document = FaceDocument(id: "a", name: "NORTHFIELD", layers: [FaceLayer(kind: .image, width: 199, height: 242, asset: "L0.png")], notes: [FaceNote(.missingFont, "Missing-Font")])
        let package = FacePackage(document: document, assets: ["L0.png": Data([1, 2, 3])])
        XCTAssertEqual(try FacePackage.decode(try package.encoded()), package)
        XCTAssertThrowsError(try FacePackage.decode(Data([0, 1, 2]))) { XCTAssertEqual($0 as? FacePackage.PackageError, .broken) }
        var newer = package; newer.format = 99
        XCTAssertThrowsError(try FacePackage.decode(try newer.encoded())) { XCTAssertEqual($0 as? FacePackage.PackageError, .newerFormat(99)) }
    }

    func testFontNameMatching() {
        XCTAssertEqual(FontNames.normalize("Azonix-Regular"), "azonixregular")
        XCTAssertEqual(FontNames.normalize("Cape_Corn"), "capecorn")
        let font = UserFont(names: ["Azonix", "Azonix Regular", ""], fileExtension: "otf", data: Data([1]))
        XCTAssertTrue(font.matches("AzonixRegular"))
        XCTAssertTrue(font.matches("azonix"))
        XCTAssertFalse(font.matches("Azonix Bold"))
        XCTAssertFalse(font.matches(""))
    }

    func testApplyUserFonts() {
        let missing = FontSpec(name: "AzonixRegular", asset: nil, size: 16, uppercase: false)
        let embedded = FontSpec(name: "Northfield-Numbers", asset: "L2.ttf", size: 13, uppercase: false)
        let document = FaceDocument(id: "a", name: "NORTHFIELD", layers: [
            FaceLayer(kind: .date, width: 1, height: 1, font: missing, dateFormat: "dd"),
            FaceLayer(kind: .numberRing, width: 1, height: 1, font: missing),
            FaceLayer(kind: .date, width: 1, height: 1, font: embedded, dateFormat: "dd"),
            FaceLayer(kind: .text, width: 1, height: 1, font: FontSpec(name: "Other", asset: nil, size: 1, uppercase: false), string: "N"),
        ], notes: [FaceNote(.missingFont, "AzonixRegular"), FaceNote(.missingFont, "Other"), FaceNote(.unsupportedLayer, "天気")])
        var package = FacePackage(document: document, assets: ["L2.ttf": Data([9])])
        let azonix = UserFont(names: ["Azonix", "Azonix Regular"], fileExtension: "otf", data: Data([1, 2, 3]))

        XCTAssertEqual(package.apply(fonts: [azonix]), ["AzonixRegular"])
        XCTAssertEqual(package.document.layers[0].font?.asset, "F-azonixregular.otf")
        XCTAssertEqual(package.document.layers[1].font?.asset, "F-azonixregular.otf")
        XCTAssertEqual(package.document.layers[2].font?.asset, "L2.ttf")          // 入っていたフォントは変えない
        XCTAssertNil(package.document.layers[3].font?.asset)                       // 合うものが無い
        XCTAssertEqual(package.assets["F-azonixregular.otf"], Data([1, 2, 3]))
        XCTAssertEqual(package.document.notes, [FaceNote(.missingFont, "Other"), FaceNote(.unsupportedLayer, "天気")])
        // もう一度当てても何も変わらない
        XCTAssertEqual(package.apply(fonts: [azonix]), [])
    }

    func testHexColors() {
        let c = ClockMath.rgba("#FF5A1F80")!
        XCTAssertEqual(c.r, 1, accuracy: 1e-9); XCTAssertEqual(c.g, 90.0 / 255, accuracy: 1e-9)
        XCTAssertEqual(c.a, 128.0 / 255, accuracy: 1e-9)
        XCTAssertEqual(ClockMath.rgba("ffffff")!.a, 1)
        XCTAssertNil(ClockMath.rgba("#12345"))
        XCTAssertNil(ClockMath.rgba("#GGGGGGGG"))
    }
}
