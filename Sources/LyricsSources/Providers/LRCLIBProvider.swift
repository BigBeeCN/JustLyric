import Foundation
import LyricsKit

/// LRCLIB — community line-synced LRC. `syncedLyrics` ⇒ .lrc,
/// `plainLyrics` ⇒ .plain, `instrumental: true` ⇒ instrumental.
/// Ported from spikes/lyricsctl Providers2.swift (verified live in P0).
public struct LRCLIBProvider: LyricsProvider {
    public let source: LyricsSource = .lrclib
    private let http: LyricsHTTPClient
    public init(http: LyricsHTTPClient = LyricsHTTPClient()) { self.http = http }

    private static let UA = "Lyricify-macOS (https://github.com/WXRIW/Lyricify-App)"

    public func search(_ q: SearchQuery) async throws -> [LyricsSearchCandidate] {
        var url = "https://lrclib.net/api/search?track_name="
            + http.percentEncode(q.title)
        if !q.artistString.isEmpty {
            url += "&artist_name=\(http.percentEncode(q.artistString))"
        }
        if let album = q.album {
            url += "&album_name=\(http.percentEncode(album))"
        }
        if let duration = q.durationMs {
            url += "&duration=\(duration / 1000)"
        }
        let raw = try await http.get(url, headers: ["User-Agent": Self.UA])
        guard let data = raw.data(using: .utf8),
              let items = try? JSONDecoder().decode([LRCLIBItem].self, from: data)
        else { return [] }
        return items.map { item in
            LyricsSearchCandidate(
                id: String(item.id),
                title: item.trackName ?? q.title,
                artists: (item.artistName ?? "")
                    .split(separator: ",").map(String.init),
                album: item.albumName,
                durationMs: item.duration.map { Int($0 * 1000) })
        }
    }

    public func fetch(_ c: LyricsSearchCandidate) async throws -> FetchedLyrics {
        let raw = try await http.get(
            "https://lrclib.net/api/get/\(c.id)",
            headers: ["User-Agent": Self.UA])
        guard let data = raw.data(using: .utf8),
              let item = try? JSONDecoder().decode(LRCLIBItem.self, from: data)
        else { return .empty }
        if item.instrumental == true { return .instrumental }
        if let synced = item.syncedLyrics, !synced.isEmpty {
            return .lyrics(RawLyrics(format: .lrc, text: synced))
        }
        if let plain = item.plainLyrics, !plain.isEmpty {
            return .lyrics(RawLyrics(format: .plain, text: plain))
        }
        return .empty
    }

    struct LRCLIBItem: Decodable {
        let id: Int
        let trackName: String?
        let artistName: String?
        let albumName: String?
        let duration: Double?
        let instrumental: Bool?
        let syncedLyrics: String?
        let plainLyrics: String?
    }
}
