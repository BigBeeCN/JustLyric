// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "JustLyric",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "LyricsKit", targets: ["LyricsKit"]),
        .library(name: "NowPlaying", targets: ["NowPlaying"]),
        .library(name: "LyricsSources", targets: ["LyricsSources"]),
        .library(name: "LyricsStore", targets: ["LyricsStore"]),
        .library(name: "LyricsUI", targets: ["LyricsUI"]),
        .executable(name: "jlctl", targets: ["jlctl"]),
    ],
    targets: [
        .target(name: "LyricsKit"),
        .target(
            name: "NowPlaying",
            dependencies: ["LyricsKit"],
            resources: [.process("Resources")]
        ),
        .target(
            name: "LyricsSources",
            dependencies: ["LyricsKit"],
            resources: [.process("Resources")]
        ),
        .target(
            name: "LyricsStore",
            dependencies: ["LyricsKit", "LyricsSources"]
        ),
        .target(name: "LyricsUI", dependencies: ["LyricsKit"]),
        .executableTarget(
            name: "jlctl",
            dependencies: ["LyricsKit", "NowPlaying", "LyricsSources",
                           "LyricsStore"]
        ),
        .testTarget(name: "LyricsKitTests", dependencies: ["LyricsKit"]),
        .testTarget(name: "NowPlayingTests", dependencies: ["NowPlaying"]),
        .testTarget(name: "LyricsSourcesTests", dependencies: ["LyricsSources"]),
        .testTarget(name: "LyricsStoreTests", dependencies: ["LyricsStore"]),
        .testTarget(name: "LyricsUITests", dependencies: ["LyricsUI"]),
    ]
)
