// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "lyricsctl",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "lyricsctl", path: "Sources/lyricsctl")
    ],
    swiftLanguageModes: [.v5]
)
