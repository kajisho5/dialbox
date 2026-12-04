// swift-tools-version:5.9
// 読み取りと計算の部分（画面を持たない共通部品）だけを、Mac なしでも試験できるようにするための定義。
// アプリ本体は project.yml（XcodeGen）から作る。
import PackageDescription

let package = Package(
    name: "DialboxCore",
    products: [.library(name: "DialboxCore", targets: ["DialboxCore"])],
    targets: [
        .target(name: "DialboxCore", path: "Shared/Core"),
        .testTarget(name: "DialboxCoreTests", dependencies: ["DialboxCore"], path: "Tests/DialboxCoreTests",
                    resources: [.copy("Fixtures")]),
    ]
)
