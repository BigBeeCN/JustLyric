import Foundation
import LyricsKit
import LyricsSources

/// Player-independent song identity (P2c §2): normalized title + sorted
/// normalized artist set. Duration is deliberately NOT part of the key —
/// it's stored alongside and compared with a ±3.5 s tolerance on lookup.
public enum SongKey {

    public static func key(title: String, artist: String) -> String {
        var artists = TextNormalize.artistSet(
            TextNormalize.splitArtists(artist))
        artists.formUnion(featuredArtists(inTitle: title))
        return TextNormalize.title(title)
            + "|" + artists.sorted().joined(separator: ",")
    }

    /// Artists named inside the title itself ("Song (feat. A & B)") so the
    /// key matches whether the feature is in the artist field or the title.
    static func featuredArtists(inTitle title: String) -> Set<String> {
        let folded = TextNormalize.fold(title)
        var out = Set<String>()
        let re = try! NSRegularExpression(
            pattern: "(?:feat\\.?|ft\\.)\\s+([^)\\[\\]]+)",
            options: [.caseInsensitive])
        let matches = re.matches(
            in: folded, range: NSRange(folded.startIndex..., in: folded))
        for m in matches {
            guard let r = Range(m.range(at: 1), in: folded) else { continue }
            out.formUnion(TextNormalize.artistSet([String(folded[r])]))
        }
        return out
    }

    public static func key(track: TrackRef) -> String {
        key(title: track.title, artist: track.artist)
    }
}
