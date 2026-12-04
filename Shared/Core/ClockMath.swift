import Foundation

/// 時刻から針の角度などを出す計算。画面を持たないので、どの機械でも試験できる。
public enum ClockMath {
    /// 針の角度（12 時の向きを 0 度、時計回り）
    /// - Parameter smooth: 少しずつ動かすか。false なら、秒針は 1 秒ごと、分針は 1 分ごとに進む（時針には効かない）
    public static func handAngle(_ unit: HandUnit, date: Date, calendar: Calendar, smooth: Bool = true) -> Double {
        let c = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let hour = Double(c.hour ?? 0), minute = Double(c.minute ?? 0), second = Double(c.second ?? 0)
        let fraction = Double(c.nanosecond ?? 0) / 1_000_000_000
        switch unit {
        case .hour:
            return (hour.truncatingRemainder(dividingBy: 12) + minute / 60 + second / 3600) * 30
        case .minute:
            return (minute + (smooth ? second / 60 : 0)) * 6
        case .second:
            return (second + (smooth ? fraction : 0)) * 6
        }
    }

    /// 月の満ち欠けの位置。0 が新月、0.5 が満月、1 の手前でまた新月に戻る。
    /// 2000 年 1 月 6 日 18:14（世界時）の新月から、平均の周期 29.530588853 日で数える簡易計算。
    /// 実際の月とは最大で半日ほどずれる。
    public static func moonPhase(_ date: Date) -> Double {
        let knownNewMoon = 947_182_440.0   // 2000-01-06 18:14:00 UTC（1970 年からの秒）
        let period = 29.530588853 * 86_400
        let phase = (date.timeIntervalSince1970 - knownNewMoon).truncatingRemainder(dividingBy: period) / period
        return phase < 0 ? phase + 1 : phase
    }

    /// 満ち欠けを横一列のコマ送り画像のコマ番号に直す（0 番が新月）
    public static func moonFrame(_ date: Date, frames: Int) -> Int {
        guard frames > 0 else { return 0 }
        // 掛け算の結果が整数に収まらないほど大きいコマ数でも落ちないよう、先に上限をかける
        let count = min(frames, 1_000_000)
        return Int((moonPhase(date) * Double(count)).rounded()) % count
    }

    /// 文字盤の基準サイズを、画面に切れずに収める倍率
    public static func fitScale(canvasWidth: Double, canvasHeight: Double, screenWidth: Double, screenHeight: Double) -> Double {
        guard canvasWidth > 0, canvasHeight > 0 else { return 1 }
        return min(screenWidth / canvasWidth, screenHeight / canvasHeight)
    }

    /// 数字のリングの、i 番目（0 が 12 時の位置）の中心。square なら角丸の四角に沿わせる。
    /// 戻り値は中心からの位置（右と下がプラス）
    public static func ringPosition(index: Int, count: Int, halfWidth: Double, halfHeight: Double, square: Bool) -> (x: Double, y: Double) {
        guard count > 0 else { return (0, 0) }
        let angle = Double(index) / Double(count) * 2 * Double.pi
        let sx = sin(angle), cy = -cos(angle)
        if !square { return (sx * halfWidth, cy * halfHeight) }
        // 中心から角度の向きに伸ばし、四角の辺に当たる所まで
        let tx = abs(sx) < 1e-9 ? Double.infinity : halfWidth / abs(sx)
        let ty = abs(cy) < 1e-9 ? Double.infinity : halfHeight / abs(cy)
        let t = min(tx, ty)
        return (sx * t, cy * t)
    }

    /// 12 個の数字を四角く並べる時の位置（中心からの割合。x は横幅の半分、y は高さの半分に対する値）。
    /// 0 番が 12 時、1 番が 1 時…。実物のサムネイル 1 枚から測った並びで、
    /// 角の 4 か所は辺の途中（横 0.75、縦 0.56）に置かれていた。
    public static let squareDial12: [(x: Double, y: Double)] = [
        (0, -1), (0.75, -1), (1, -0.56), (1, 0), (1, 0.56), (0.75, 1),
        (0, 1), (-0.75, 1), (-1, 0.56), (-1, 0), (-1, -0.56), (-0.75, -1),
    ]

    /// 数字のリングの i 番目（0 が 12 時の位置）に出す数字。12 個なら 12, 1, 2 … 11
    public static func ringLabel(index: Int, count: Int) -> String {
        guard count > 0 else { return "" }
        let n = index % count
        return String(n == 0 ? count : n)
    }

    /// 電池やカロリーの値を 0〜1 の進み具合に直す。目標が無い・0 以下の時は 0
    public static func progress(value: Double?, goal: Double?) -> Double {
        guard let value, let goal, goal > 0, value.isFinite else { return 0 }
        return min(1, max(0, value / goal))
    }

    /// #RRGGBB か #RRGGBBAA を 0〜1 の 4 つの数に直す。読めなければ nil
    public static func rgba(_ hex: String) -> (r: Double, g: Double, b: Double, a: Double)? {
        var s = hex
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let v = UInt64(s, radix: 16) else { return nil }
        if s.count == 6 {
            return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255, 1)
        }
        return (Double((v >> 24) & 0xFF) / 255, Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }
}
