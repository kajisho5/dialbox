import Foundation

/// Apple のバイナリ plist（bplist00）を読む最小の読み取り器。
/// .clock2 は NSKeyedArchiver 形式で、UID（部品どうしの参照）を含む。
/// 標準の PropertyListSerialization は UID を扱いにくいため、自前で読む。
public enum PlistValue: Equatable {
    case null
    case bool(Bool)
    case int(Int64)
    case real(Double)
    case string(String)
    case data(Data)
    case uid(Int)
    case array([PlistValue])
    case dict([String: PlistValue])

    public var stringValue: String? { if case .string(let s) = self { return s }; return nil }
    public var dataValue: Data? { if case .data(let d) = self { return d }; return nil }
    public var uidValue: Int? { if case .uid(let u) = self { return u }; return nil }
    public var arrayValue: [PlistValue]? { if case .array(let a) = self { return a }; return nil }
    public var dictValue: [String: PlistValue]? { if case .dict(let d) = self { return d }; return nil }
}

public enum BinaryPlistError: Error, Equatable {
    case notBinaryPlist
    case truncated
    case badObject(marker: UInt8)
    case tooDeep
    /// 部品をたどる回数が多すぎる（同じ部品を何度も指して、読む量を爆発させる形のファイル）
    case tooComplex
}

public struct BinaryPlistReader {
    private let bytes: [UInt8]
    private var offsets: [Int] = []
    private var refSize = 0
    private static let maxDepth = 64
    /// 部品をたどる回数の上限。実物の .clock2 は 10 回ほどなので、十分に余裕がある
    private static let maxVisits = 100_000
    private var visits = 0

    public init(data: Data) { self.bytes = [UInt8](data) }

    public mutating func read() throws -> PlistValue {
        guard bytes.count >= 40, Array(bytes[0..<8]) == Array("bplist00".utf8) else {
            throw BinaryPlistError.notBinaryPlist
        }
        let t = bytes.count - 32
        let offsetSize = Int(bytes[t + 6])
        refSize = Int(bytes[t + 7])
        let count = try uint(at: t + 8, size: 8)
        let top = try uint(at: t + 16, size: 8)
        let tableOffset = try uint(at: t + 24, size: 8)
        guard offsetSize >= 1, offsetSize <= 8, refSize >= 1, refSize <= 8, count > 0, top < count,
              count <= bytes.count, tableOffset <= bytes.count - count * offsetSize else {
            throw BinaryPlistError.truncated
        }
        offsets = try (0..<count).map { try uint(at: tableOffset + $0 * offsetSize, size: offsetSize) }
        return try object(top, depth: 0)
    }

    private func uint(at pos: Int, size: Int) throws -> Int {
        guard pos >= 0, size >= 0, pos <= bytes.count - size else { throw BinaryPlistError.truncated }
        var v: UInt64 = 0
        for i in 0..<size { v = (v << 8) | UInt64(bytes[pos + i]) }
        guard v <= UInt64(Int.max) else { throw BinaryPlistError.truncated }
        return Int(v)
    }

    /// 長さ付きの部品（文字・データ・配列・辞書）の「個数」と「中身の開始位置」を返す
    private func count(at pos: Int, low: UInt8) throws -> (Int, Int) {
        if low != 0x0F { return (Int(low), pos + 1) }
        guard pos + 1 < bytes.count else { throw BinaryPlistError.truncated }
        let size = 1 << Int(bytes[pos + 1] & 0x0F)
        return (try uint(at: pos + 2, size: size), pos + 2 + size)
    }

    private mutating func object(_ index: Int, depth: Int) throws -> PlistValue {
        guard depth < Self.maxDepth else { throw BinaryPlistError.tooDeep }
        visits += 1
        guard visits <= Self.maxVisits else { throw BinaryPlistError.tooComplex }
        guard index >= 0, index < offsets.count else { throw BinaryPlistError.truncated }
        let pos = offsets[index]
        guard pos < bytes.count else { throw BinaryPlistError.truncated }
        let marker = bytes[pos]
        let high = marker >> 4, low = marker & 0x0F
        switch high {
        case 0x0:
            switch marker {
            case 0x00: return .null
            case 0x08: return .bool(false)
            case 0x09: return .bool(true)
            default: throw BinaryPlistError.badObject(marker: marker)
            }
        case 0x1:
            let size = 1 << Int(low)
            guard size <= 16, pos + 1 <= bytes.count - size else { throw BinaryPlistError.truncated }
            var v: UInt64 = 0
            for i in max(0, size - 8)..<size { v = (v << 8) | UInt64(bytes[pos + 1 + i]) }
            return .int(Int64(bitPattern: v))
        case 0x2, 0x3:
            let size = 1 << Int(low)
            guard pos + 1 <= bytes.count - size else { throw BinaryPlistError.truncated }
            if size == 4 {
                var v: UInt32 = 0
                for i in 0..<4 { v = (v << 8) | UInt32(bytes[pos + 1 + i]) }
                return .real(Double(Float(bitPattern: v)))
            } else if size == 8 {
                var v: UInt64 = 0
                for i in 0..<8 { v = (v << 8) | UInt64(bytes[pos + 1 + i]) }
                return .real(Double(bitPattern: v))
            }
            throw BinaryPlistError.badObject(marker: marker)
        case 0x4:
            let (n, start) = try count(at: pos, low: low)
            guard start <= bytes.count - n else { throw BinaryPlistError.truncated }
            return .data(Data(bytes[start..<(start + n)]))
        case 0x5:
            let (n, start) = try count(at: pos, low: low)
            guard start <= bytes.count - n else { throw BinaryPlistError.truncated }
            return .string(String(decoding: bytes[start..<(start + n)], as: UTF8.self))
        case 0x6:
            let (n, start) = try count(at: pos, low: low)
            guard n <= (bytes.count - start) / 2 else { throw BinaryPlistError.truncated }
            var units = [UInt16](); units.reserveCapacity(n)
            for i in 0..<n { units.append(UInt16(bytes[start + i * 2]) << 8 | UInt16(bytes[start + i * 2 + 1])) }
            return .string(String(decoding: units, as: UTF16.self))
        case 0x8:
            return .uid(try uint(at: pos + 1, size: Int(low) + 1))
        case 0xA:
            let (n, start) = try count(at: pos, low: low)
            guard n <= (bytes.count - start) / refSize else { throw BinaryPlistError.truncated }
            var items = [PlistValue]()
            items.reserveCapacity(min(n, 1024))
            for i in 0..<n {
                items.append(try object(try uint(at: start + i * refSize, size: refSize), depth: depth + 1))
            }
            return .array(items)
        case 0xD:
            let (n, start) = try count(at: pos, low: low)
            guard n <= (bytes.count - start) / (refSize * 2) else { throw BinaryPlistError.truncated }
            var out = [String: PlistValue]()
            for i in 0..<n {
                let k = try object(try uint(at: start + i * refSize, size: refSize), depth: depth + 1)
                let v = try object(try uint(at: start + (n + i) * refSize, size: refSize), depth: depth + 1)
                guard case .string(let key) = k else { throw BinaryPlistError.badObject(marker: marker) }
                out[key] = v
            }
            return .dict(out)
        default:
            throw BinaryPlistError.badObject(marker: marker)
        }
    }
}
