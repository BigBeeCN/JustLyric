// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "karaoke",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "karaoke", path: "Sources/karaoke")
    ],
    swiftLanguageModes: [.v5]
)
