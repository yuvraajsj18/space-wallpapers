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
    targets: [
        .target(
            name: "SpaceWallpapersCore",
            path: "Sources/SpaceWallpapersCore"
        ),
        .executableTarget(
            name: "SpaceWallpapers",
            dependencies: ["SpaceWallpapersCore"],
            path: "Sources/SpaceWallpapers"
        ),
        .testTarget(
            name: "SpaceWallpapersCoreTests",
            dependencies: ["SpaceWallpapersCore"],
            path: "Tests/SpaceWallpapersCoreTests"
        )
    ]
)
