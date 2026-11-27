// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "mrstream",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "mrstream", path: "Sources/mrstream")
    ],
    swiftLanguageModes: [.v5]
)
