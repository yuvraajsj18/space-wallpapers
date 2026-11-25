// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpaceWallpapers",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "SpaceWallpapersCore",
            targets: ["SpaceWallpapersCore"]
        ),
        .executable(
            name: "SpaceWallpapers",
            targets: ["SpaceWallpapers"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0")
    ],
    targets: [
        .target(
            name: "SpaceWallpapersCore",
            path: "Sources/SpaceWallpapersCore"
        ),
        .executableTarget(
            name: "SpaceWallpapers",
            dependencies: [
                "SpaceWallpapersCore",
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "Sources/SpaceWallpapers"
        ),
        .testTarget(
            name: "SpaceWallpapersCoreTests",
            dependencies: ["SpaceWallpapersCore"],
            path: "Tests/SpaceWallpapersCoreTests"
        )
    ]
)
