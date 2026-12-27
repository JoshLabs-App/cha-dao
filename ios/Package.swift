// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ChaDaoPackStore",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(name: "PackStoreCore", targets: ["PackStoreCore"])
    ],
    targets: [
        .target(
            name: "PackStoreCore",
            path: "ChaDao/Sources/PackStoreCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "ChaDaoPackStoreTests",
            dependencies: ["PackStoreCore"],
            path: "Tests/ChaDaoPackStoreTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
