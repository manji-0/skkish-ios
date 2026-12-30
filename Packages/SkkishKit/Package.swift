// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "SkkishKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "SkkishCore", targets: ["SkkishCore"]),
        .library(name: "SkkishConversion", targets: ["SkkishConversion"]),
    ],
    dependencies: [
        // 1.0 までマイナー更新でも破壊的変更があり得るため固定する。
        .package(url: "https://github.com/azooKey/AzooKeyKanaKanjiConverter", exact: "0.11.2"),
    ],
    targets: [
        .target(name: "SkkishCore"),
        .target(
            name: "SkkishConversion",
            dependencies: [
                "SkkishCore",
                .product(name: "KanaKanjiConverterModuleWithDefaultDictionary", package: "AzooKeyKanaKanjiConverter"),
            ]
        ),
        .testTarget(name: "SkkishCoreTests", dependencies: ["SkkishCore"]),
        .testTarget(name: "SkkishConversionTests", dependencies: ["SkkishConversion"]),
    ]
)
