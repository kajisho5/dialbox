import CoreText
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

extension Color {
    /// #RRGGBB / #RRGGBBAA。読めない時は白
    init(hex: String) {
        if let c = ClockMath.rgba(hex) {
            self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
        } else {
            self = .white
        }
    }
}

/// 文字盤 1 枚を描く。iPhone のプレビューと Watch の本番で同じものを使う。
enum FaceRenderer {
    /// 月の満ち欠けの記号（SF Symbols）。0 番が新月
    static let moonSymbols = [
        "moonphase.new.moon", "moonphase.waxing.crescent", "moonphase.first.quarter", "moonphase.waxing.gibbous",
        "moonphase.full.moon", "moonphase.waning.gibbous", "moonphase.last.quarter", "moonphase.waning.crescent",
    ]

    /// 歩数のリングの満タン。ファイルに目標の値が無いため、仮に 1 万歩とする（実物での確認はまだ）
    static let stepsGoal = 10_000.0

    static func draw(_ face: LoadedFace, in context: inout GraphicsContext, size: CGSize, date: Date,
                     values: LiveValues, dimmed: Bool, calendar: Calendar = .current) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
        let doc = face.document
        let s = ClockMath.fitScale(canvasWidth: doc.canvasWidth, canvasHeight: doc.canvasHeight,
                                   screenWidth: size.width, screenHeight: size.height)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        context.clip(to: Path(CGRect(x: center.x - doc.canvasWidth * s / 2, y: center.y - doc.canvasHeight * s / 2,
                                     width: doc.canvasWidth * s, height: doc.canvasHeight * s)))

        for layer in doc.layers {
            // 手首を下げた暗い表示では秒針を出さない（1 分ごとにしか描き直さないため）
            if dimmed, layer.hand?.unit == .second { continue }
            var ctx = context
            ctx.translateBy(x: center.x + layer.x * s, y: center.y + layer.y * s)
            if layer.rotation != 0 { ctx.rotate(by: .degrees(layer.rotation)) }
            ctx.opacity = layer.alpha
            let w = layer.width * s, h = layer.height * s
            let color = Color(hex: layer.colorHex)

            switch layer.kind {
            case .image:
                if let name = layer.asset, let image = face.images[name] { drawFit(image, in: &ctx, width: w, height: h, tint: nil) }

            case .imageStrip:
                if let name = layer.asset, let frames = face.stripFrames[name], !frames.isEmpty {
                    drawFit(frames[ClockMath.moonFrame(date, frames: frames.count)], in: &ctx, width: w, height: h, tint: nil)
                }

            case .hand:
                guard let hand = layer.hand else { continue }
                ctx.rotate(by: .degrees(ClockMath.handAngle(hand.unit, date: date, calendar: calendar, smooth: hand.smooth)))
                if hand.isImage {
                    if let name = layer.asset, let image = face.images[name] {
                        drawFit(image, in: &ctx, width: w, height: h, tint: layer.tint ? color : nil)
                    }
                } else {
                    drawVectorHand(hand, in: &ctx, half: min(w, h) / 2, scale: s, color: color)
                }

            case .date:
                guard let pattern = layer.dateFormat else { continue }
                drawText(DateText.string(date, pattern: pattern, calendar: calendar), layer: layer, face: face, in: &ctx, width: w, scale: s, color: color)

            case .text:
                // 弧に沿わせる指定（curve）は未対応。まっすぐ描く
                drawText(layer.string ?? "", layer: layer, face: face, in: &ctx, width: w, scale: s, color: color)

            case .dataLabel:
                guard let source = layer.dataSource else { continue }
                drawText(dataString(source, values), layer: layer, face: face, in: &ctx, width: w, scale: s, color: color)

            case .shape:
                let rect = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
                ctx.fill(Path(ellipseIn: rect), with: .color(color))
                if let shape = layer.shape, shape.outlineWidth > 0 {
                    ctx.stroke(Path(ellipseIn: rect), with: .color(Color(hex: shape.outlineHex)), lineWidth: shape.outlineWidth * s)
                }

            case .moonIcon:
                let index = Int((ClockMath.moonPhase(date) * 8).rounded()) % 8
                let symbol = Text(Image(systemName: moonSymbols[index])).font(.system(size: h * 0.9)).foregroundColor(color)
                ctx.draw(symbol, at: .zero, anchor: .center)

            case .numberRing:
                guard let ring = layer.ring else { continue }
                // 画面の端からの余白。実物 1 枚（余白の倍率 0.8）から測って合わせた値
                let inset = 27 / max(0.1, ring.paddingScale)
                let halfW = (doc.canvasWidth / 2 - inset) * s, halfH = (doc.canvasHeight / 2 - inset) * s
                let font = resolveFont(layer.font, face: face, size: (layer.font?.size ?? 20) * ring.itemScale * s)
                for i in 0..<ring.count {
                    let p: (x: Double, y: Double)
                    if ring.square, ring.count == 12 {
                        p = (ClockMath.squareDial12[i].x * halfW, ClockMath.squareDial12[i].y * halfH)
                    } else {
                        let r = min(halfW, halfH)
                        p = ClockMath.ringPosition(index: i, count: ring.count, halfWidth: ring.square ? halfW : r,
                                                   halfHeight: ring.square ? halfH : r, square: ring.square)
                    }
                    let label = Text(ClockMath.ringLabel(index: i, count: ring.count)).font(font).foregroundColor(color)
                    ctx.draw(label, at: CGPoint(x: p.x, y: p.y), anchor: .center)
                }

            case .dataRing:
                guard let arc = layer.arc, let source = layer.dataSource else { continue }
                let lineWidth = arc.thickness * s
                let radius = max(0, min(w, h) / 2 - lineWidth / 2)
                let style = StrokeStyle(lineWidth: lineWidth, lineCap: arc.rounded ? .round : .butt)
                // SwiftUI は下向きがプラスなので、clockwise: false が見た目の時計回りになる。-90 度が 12 時の向き
                func arcPath(_ sweep: Double) -> Path {
                    var path = Path()
                    path.addArc(center: .zero, radius: radius, startAngle: .degrees(-90), endAngle: .degrees(-90 + sweep), clockwise: false)
                    return path
                }
                if let background = ClockMath.rgba(arc.backgroundHex), background.a > 0 {
                    ctx.stroke(arcPath(arc.sweep), with: .color(Color(hex: arc.backgroundHex)), style: style)
                }
                let progress = dataProgress(source, values)
                if progress > 0 {
                    ctx.stroke(arcPath(arc.sweep * progress), with: .color(Color(hex: arc.startHex)), style: style)
                }
            }
        }
    }

    // MARK: - 部品ごとの描き方

    /// 画像を、縦横の比を変えずに枠へ収めて中央に描く
    private static func drawFit(_ image: CGImage, in ctx: inout GraphicsContext, width: Double, height: Double, tint: Color?) {
        let iw = Double(image.width), ih = Double(image.height)
        guard iw > 0, ih > 0 else { return }
        let r = min(width / iw, height / ih)
        let rect = CGRect(x: -iw * r / 2, y: -ih * r / 2, width: iw * r, height: ih * r)
        if let tint {
            var resolved = ctx.resolve(Image(decorative: image, scale: 1).renderingMode(.template))
            resolved.shading = .color(tint)
            ctx.draw(resolved, in: rect)
        } else {
            ctx.draw(Image(decorative: image, scale: 1), in: rect)
        }
    }

    /// 線で描く針。ファイルには形の名前しか無いので、長さと太さは実物のサムネイルに目で合わせた値
    private static func drawVectorHand(_ hand: HandSpec, in ctx: inout GraphicsContext, half: Double, scale s: Double, color: Color) {
        let length: Double
        switch hand.unit {
        case .hour: length = half * 0.6
        case .minute: length = half * 0.85
        case .second: length = half * 0.98
        }
        func line(from: Double, to: Double, width: Double, cap: CGLineCap) {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: -from))
            path.addLine(to: CGPoint(x: 0, y: -to))
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: cap))
        }
        if hand.unit == .second {
            line(from: -length * 0.15, to: length, width: 1.2 * s, cap: .round)
            ctx.fill(Path(ellipseIn: CGRect(x: -2.5 * s, y: -2.5 * s, width: 5 * s, height: 5 * s)), with: .color(color))
            return
        }
        if hand.vectorStyle == "classicOutline" {
            // 細い軸の先に、白いふち取りの長丸が付く形
            let stem = length * 0.28
            let width = (hand.unit == .hour ? 7.0 : 6.0) * s
            line(from: 0, to: stem, width: 1.5 * s, cap: .butt)
            let body = CGRect(x: -width / 2, y: -length, width: width, height: length - stem)
            ctx.stroke(Path(roundedRect: body, cornerRadius: width / 2), with: .color(color), lineWidth: 1.6 * s)
            ctx.stroke(Path(ellipseIn: CGRect(x: -3 * s, y: -3 * s, width: 6 * s, height: 6 * s)), with: .color(color), lineWidth: 1.5 * s)
        } else {
            line(from: 0, to: length, width: (hand.unit == .hour ? 5.0 : 4.0) * s, cap: hand.vectorStyle == "rounded" ? .round : .butt)
        }
    }

    private static func drawText(_ string: String, layer: FaceLayer, face: LoadedFace, in ctx: inout GraphicsContext,
                                 width: Double, scale s: Double, color: Color) {
        let shown = layer.font?.uppercase == true ? string.uppercased() : string
        let text = Text(shown).font(resolveFont(layer.font, face: face, size: (layer.font?.size ?? 20) * s)).foregroundColor(color)
        switch layer.alignment {
        case "leading": ctx.draw(text, at: CGPoint(x: -width / 2, y: 0), anchor: .leading)
        case "trailing": ctx.draw(text, at: CGPoint(x: width / 2, y: 0), anchor: .trailing)
        default: ctx.draw(text, at: .zero, anchor: .center)
        }
    }

    /// 使うフォントを決める。1) ファイルに入っていたフォント 2) 端末にある同じ名前のフォント 3) 代用（丸みのある標準フォント）
    static func resolveFont(_ spec: FontSpec?, face: LoadedFace, size: Double) -> Font {
        if let asset = spec?.asset, let descriptor = face.fontDescriptors[asset] {
            return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
        }
        #if canImport(UIKit)
        if let name = spec?.name, !name.isEmpty, UIFont(name: name, size: size) != nil {
            return .custom(name, fixedSize: size)
        }
        #endif
        return .system(size: size, weight: .semibold, design: .rounded)
    }

    static func dataString(_ source: DataSource, _ values: LiveValues) -> String {
        switch source {
        case .battery:
            guard let v = values.battery else { return "--" }
            return String(Int((v * 100).rounded()))
        case .steps:
            guard let v = values.steps else { return "--" }
            return v.formatted(.number.precision(.fractionLength(0)))
        case .distance:
            guard let v = values.distanceMeters else { return "--" }
            return Measurement(value: v, unit: UnitLength.meters)
                .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(1))))
        case .activeEnergy:
            guard let v = values.activeEnergy else { return "--" }
            return String(Int(v.rounded()))
        }
    }

    static func dataProgress(_ source: DataSource, _ values: LiveValues) -> Double {
        switch source {
        case .battery: return ClockMath.progress(value: values.battery, goal: 1)
        case .steps: return ClockMath.progress(value: values.steps, goal: stepsGoal)
        case .activeEnergy: return ClockMath.progress(value: values.activeEnergy, goal: values.activeEnergyGoal)
        case .distance: return 0   // 距離には決まった目標が無い
        }
    }
}

/// 日付を文字にする。書式ごとの変換器は作るのが重いので、使い回す
enum DateText {
    private static var formatters: [String: DateFormatter] = [:]
    private static let lock = NSLock()

    static func string(_ date: Date, pattern: String, calendar: Calendar) -> String {
        lock.lock(); defer { lock.unlock() }
        let key = pattern + "|" + calendar.timeZone.identifier + "|" + Locale.current.identifier
        let formatter: DateFormatter
        if let cached = formatters[key] {
            formatter = cached
        } else {
            formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale.current
            formatter.dateFormat = pattern
            formatters[key] = formatter
        }
        return formatter.string(from: date)
    }
}

/// 文字盤 1 枚を、指定の時刻で描く板
struct FaceCanvas: View {
    let face: LoadedFace
    let date: Date
    var values = LiveValues()
    var dimmed = false

    var body: some View {
        Canvas(opaque: true) { context, size in
            FaceRenderer.draw(face, in: &context, size: size, date: date, values: values, dimmed: dimmed)
        }
        .accessibilityLabel(Text("文字盤 \(face.document.name)"))
    }
}

/// 時刻に合わせて描き直し続ける文字盤
struct LiveFaceView: View {
    let face: LoadedFace
    var values = LiveValues()
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        if dimmed || !face.hasSecondHand {
            // 暗い表示の時と、秒針が無い文字盤は 1 分ごと
            TimelineView(.everyMinute) { timeline in
                FaceCanvas(face: face, date: timeline.date, values: values, dimmed: dimmed)
            }
        } else if face.hasSmoothSecondHand {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                FaceCanvas(face: face, date: timeline.date, values: values)
            }
        } else {
            TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 1)) { timeline in
                FaceCanvas(face: face, date: timeline.date, values: values)
            }
        }
    }
}
