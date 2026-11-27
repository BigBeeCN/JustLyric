import Foundation

/// A track playing on some player. `key` is stable across MR diffs —
/// never use MediaRemote `contentItemIdentifier` (changes every diff).
public struct TrackRef: Sendable, Hashable {
    public var playerBundleID: String
    public var title: String
    public var artist: String
    public var album: String?
    public var durationMs: Int?

    public init(playerBundleID: String, title: String, artist: String,
                album: String? = nil, durationMs: Int? = nil) {
        self.playerBundleID = playerBundleID
        self.title = title
        self.artist = artist
        self.album = album
        self.durationMs = durationMs
    }

    /// bundle + normalized title + artist + duration rounded to seconds
    /// (duration omitted when unknown — key stays stable if it appears later).
    public var key: String {
        var parts = [looseKey]
        if let durationMs { parts.append(String(durationMs / 1000)) }
        return parts.joined(separator: "|")
    }

    /// bundle + normalized title + artist — durationless identity.
    public var looseKey: String {
        [playerBundleID, Self.normalize(title), Self.normalize(artist)]
            .joined(separator: "|")
    }

    static func normalize(_ s: String) -> String {
        s.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
