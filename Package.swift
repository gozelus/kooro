// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Capi",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CapiCore",
            targets: ["CapiCore"]
        ),
        .executable(
            name: "Capi",
            targets: ["Capi"]
        )
    ],
    targets: [
        .target(
            name: "CapiCore",
            dependencies: [],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "Capi",
            dependencies: ["CapiCore"],
            exclude: ["Theme/LIQUID_GLASS_HIG_STANDARD.md"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "CapiCoreTests",
            dependencies: ["CapiCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
