import Foundation

/// iPhone から Watch へ送る 1 つのファイルの中身：文字盤データと、Watch の画面に合わせて縮めた画像・フォント。
public struct FacePackage: Codable, Equatable, Sendable {
    /// 形式の番号。中身の形を変えたら上げる
    public static let currentFormat = 1
    public var format: Int
    public var document: FaceDocument
    public var assets: [String: Data]

    public init(document: FaceDocument, assets: [String: Data]) {
        self.format = Self.currentFormat
        self.document = document
        self.assets = assets
    }

    public enum PackageError: Error, Equatable {
        case broken
        /// 新しいアプリで作られたファイルを、古いアプリが受け取った
        case newerFormat(Int)
    }

    public func encoded() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> FacePackage {
        let package: FacePackage
        do { package = try PropertyListDecoder().decode(FacePackage.self, from: data) } catch { throw PackageError.broken }
        guard package.format <= currentFormat else { throw PackageError.newerFormat(package.format) }
        return package
    }
}
