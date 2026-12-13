// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GANCubeStudio",
    defaultLocalization: "ja",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "GANCubeStudio", targets: ["GANCubeStudio"])
    ],
    targets: [
        .target(
            name: "GANCubeCore",
            path: "Sources/GANCubeStudio",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "GANCubeStudio",
            dependencies: ["GANCubeCore"],
            path: "Sources/GANCubeStudioApp",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "GANCubeStudioTests",
            dependencies: ["GANCubeCore"],
            path: "Tests/GANCubeStudioTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
