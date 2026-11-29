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

public struct LyricsSearchCandidate: Sendable, Hashable, Codable {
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

public typealias SearchQuery = TrackQuery

/// The four lyric sources — enum order IS the tie-break priority.
public enum LyricsSource: String, Sendable, Hashable, Codable, CaseIterable {
    case qq, netease, kugou, lrclib

    public var displayName: String {
        switch self {
        case .qq: "QQ 音乐"
        case .netease: "网易云"
        case .kugou: "酷狗"
        case .lrclib: "LRCLIB"
        }
    }
    /// Compact tag for jlctl/eval tables.
    public var tag: String {
        switch self {
        case .qq: "Q"
        case .netease: "N"
        case .kugou: "K"
        case .lrclib: "L"
        }
    }
    public var priority: Int { Self.allCases.firstIndex(of: self) ?? 99 }
}

public protocol LyricsProvider: Sendable {
    var source: LyricsSource { get }
    func search(_ q: SearchQuery) async throws -> [LyricsSearchCandidate]
    func fetch(_ c: LyricsSearchCandidate) async throws -> FetchedLyrics
}

public enum FetchedLyrics: Sendable {
    case lyrics(RawLyrics)
    case instrumental
    case empty
}
