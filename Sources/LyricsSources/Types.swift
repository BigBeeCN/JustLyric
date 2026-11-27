import Foundation
import LyricsKit

public struct TrackQuery: Sendable, Hashable {
    public var title: String
    public var artists: [String]
    public var album: String?
    public var durationMs: Int?

    public init(title: String, artists: [String],
                album: String? = nil, durationMs: Int? = nil) {
        self.title = title
        self.artists = artists
        self.album = album
        self.durationMs = durationMs
    }

    public init(track: TrackRef) {
        self.init(title: track.title,
                  artists: track.artist
                    .components(separatedBy: CharacterSet(charactersIn: ",/&"))
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty },
                  album: track.album, durationMs: track.durationMs)
    }

    public var artistString: String { artists.joined(separator: ", ") }
}

public struct LyricsSearchCandidate: Sendable, Hashable {
    public var id: String
    public var title: String
    public var artists: [String]
    public var album: String?
    public var durationMs: Int?
    public var extra: [String: String]

    public init(id: String, title: String, artists: [String],
                album: String? = nil, durationMs: Int? = nil,
                extra: [String: String] = [:]) {
        self.id = id
        self.title = title
        self.artists = artists
        self.album = album
        self.durationMs = durationMs
        self.extra = extra
    }
}

/// Every fetch outcome is visible — never silently keep stale lyrics.
public enum LyricsFetchResult: Sendable {
    case hit(LyricsDocument, LyricsSearchCandidate, score: Int)
    case noResult([String])
    case failed(Error)
}
