import Foundation
import LyricsKit

/// Builds the search-query variants for one track (P2b §2): video-title
/// cleanup for non-music players / video markers, then ≤3 variants —
/// (original title, primary + all artists), (Hant→Hans of both),
/// (title, zh alias of the artist). `possiblyVideo` flags MV/live audio.
public enum SearchQueryBuilder {

    public struct Built: Sendable, Hashable {
        public var variants: [TrackQuery]   // 1–3, tried in order per source
        public var possiblyVideo: Bool
        public init(variants: [TrackQuery], possiblyVideo: Bool) {
            self.variants = variants
            self.possiblyVideo = possiblyVideo
        }
    }

    /// Player bundles that publish trustworthy music metadata — anything
    /// else (browsers, etc.) gets video-title cleanup and possiblyVideo.
    static let musicPlayerBundles: Set<String> = [
        "com.spotify.client", "com.apple.Music",
        "com.netease.163music", "com.apple.Music.MediaExtensionService",
    ]

    /// `(Official Video)`/`(Lyrics)`/`[MV]`/… markers — each match also
    /// sets possiblyVideo.
    private static let videoMarkers: [String] = [
        #"\((official( (music|lyric)? ?)?video)\)"#,
        #"\((official )?(music|lyric)? ?video\)"#,
        #"\((official )?audio\)"#, #"\((lyrics?)\)"#,
        #"\((lyric video)\)"#, #"\[(mv|official|hd|4k|music video)[^\]]*\]"#,
        #"\bMV\b"#, #"\((hd|4k|1080p|720p)\)"#,
        #"【[^】]*】"#,
    ]
    /// Channel-looking artist suffixes — "X - Title" ⇒ X is the uploader.
    private static let channelSuffixes = [
        "vevo", " - topic", "official", "官方", "records", "music",
    ]

    public static func build(track: TrackRef) -> Built {
        var title = track.title
        var artists = TextNormalize.splitArtists(track.artist)
        if artists.isEmpty, !track.artist.isEmpty {
            artists = [track.artist]
        }
        let isMusicPlayer = Self.musicPlayerBundles.contains(track.playerBundleID)

        var possiblyVideo = !isMusicPlayer
        var foundMarker = false
        for pattern in videoMarkers {
            if let re = try? NSRegularExpression(
                pattern: pattern, options: [.caseInsensitive]),
               re.firstMatch(
                in: title,
                range: NSRange(title.startIndex..., in: title)) != nil {
                foundMarker = true
                title = re.stringByReplacingMatches(
                    in: title,
                    range: NSRange(title.startIndex..., in: title),
                    withTemplate: "")
            }
        }
        // Trailing " | …" and #hashtags.
        if let bar = title.range(of: " | ", options: .backwards) {
            title = String(title[..<bar.lowerBound])
            foundMarker = true
        }
        title = title.replacingOccurrences(
            of: "#\\S+", with: "", options: .regularExpression)
        title = title.trimmingCharacters(in: .whitespaces)
        possiblyVideo = possiblyVideo || foundMarker

        // "Artist - Title" split: left part is the artist (normalized) or
        // the artist looks like a channel (VEVO/Topic/Official/官方/…).
        if let dash = title.range(of: " - ") {
            let left = String(title[..<dash.lowerBound])
            let right = String(title[dash.upperBound...])
            let leftIsArtist = !TextNormalize.artist(left).isEmpty
                && artists.contains {
                    TextNormalize.artist($0) == TextNormalize.artist(left) }
            let artistIsChannel = artists.contains { a in
                let f = TextNormalize.fold(a)
                return channelSuffixes.contains { f.hasSuffix($0) }
            }
            if leftIsArtist || artistIsChannel {
                if leftIsArtist, !artists.contains(left) {
                    artists.insert(left, at: 0)
                }
                title = right.trimmingCharacters(in: .whitespaces)
            }
        }

        var variants: [TrackQuery] = [
            TrackQuery(title: title, artists: artists,
                       album: track.album, durationMs: track.durationMs)
        ]
        // Variant 2: Hant→Hans of title + artists.
        let sTitle = TextNormalize.fold(title)
        let sArtists = artists.map(TextNormalize.fold)
        if sTitle != title || sArtists != artists {
            variants.append(TrackQuery(title: sTitle, artists: sArtists,
                                       album: track.album,
                                       durationMs: track.durationMs))
        }
        // Variant 3: zh alias of the artist (Spotify-en → 中文名).
        let aliased = artists.map { ArtistAliases.zh(for: $0) ?? $0 }
        if aliased != artists {
            variants.append(TrackQuery(title: sTitle.isEmpty ? title : sTitle,
                                       artists: aliased,
                                       album: track.album,
                                       durationMs: track.durationMs))
        }
        return Built(variants: Array(variants.prefix(3)),
                     possiblyVideo: possiblyVideo)
    }
}

/// Spotify-id → {en, zh} alias table (尝试 1, 2073 entries).
/// Index key = folded + token-sorted `en` so "Wang Leehom" hits
/// "Leehom Wang" ⇒ 王力宏; zh values folded Hant→Hans.
public enum ArtistAliases {
    private struct AliasEntry: Decodable { let en: String; let zh: String }

    private static let table: [String: String] = {
        guard let url = Bundle.module.url(
                  forResource: "artist-aliases", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode(
                  [String: AliasEntry].self, from: data) else { return [:] }
        var out: [String: String] = [:]
        for (_, v) in raw {
            out[key(v.en)] = TextNormalize.fold(v.zh)
        }
        return out
    }()

    private static func key(_ name: String) -> String {
        TextNormalize.fold(name)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.sorted().joined()
    }

    public static func zh(for artist: String) -> String? {
        table[key(artist)]
    }
}
