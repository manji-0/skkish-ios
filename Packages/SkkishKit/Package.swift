// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "SkkishKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "SkkishCore", targets: ["SkkishCore"]),
        .library(name: "SkkishConversion", targets: ["SkkishConversion"]),
    ],
    targets: [
        .target(name: "SkkishCore"),
        .target(
            name: "SkkishConversion", dependencies: ["SkkishCore", "MozcEngine"],
            resources: [.copy("Resources/mozc.data")],
            linkerSettings: [
                .linkedFramework("Foundation"), .linkedFramework("Security"),
                .linkedFramework("IOKit", .when(platforms: [.macOS])), .linkedFramework("AppKit", .when(platforms: [.macOS])),
            ]
        ),
        // Scripts/build-mozc.shで作る。
        .binaryTarget(name: "MozcEngine", path: "Binaries/MozcEngine.xcframework"),
        .testTarget(name: "SkkishCoreTests", dependencies: ["SkkishCore"]),
        .testTarget(name: "SkkishConversionTests", dependencies: ["SkkishConversion"]),
    ]
)
