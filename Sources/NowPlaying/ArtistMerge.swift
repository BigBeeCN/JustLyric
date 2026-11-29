import Foundation
import LyricsKit

/// Artist-string helpers used when fusing AS and MR metadata.
/// Spotify's AS `artist` reports only the primary artist ("Lil Peep"), which
/// can't tiebreak same-title multi-artist releases (nuts: lil skil vs rainy
/// bear versions) — MR carries the full artist line, so both are unioned
/// when they describe the same song.
extension NowPlayingService {

    nonisolated static func mergeArtists(asArtist: String?, asTitle: String,
                             mrArtist: String?, mrTitle: String?) -> String? {
        guard let asArtist, !asArtist.isEmpty else { return mrArtist ?? asArtist }
        guard let mrTitle, let mrArtist,
              TextNormalize.title(mrTitle) == TextNormalize.title(asTitle)
        else { return asArtist }
        var seen = Set<String>()
        var parts: [String] = []
        for a in TextNormalize.splitArtists(asArtist)
            + TextNormalize.splitArtists(mrArtist)
        where seen.insert(TextNormalize.artist(a)).inserted {
            parts.append(a)
        }
        return parts.isEmpty ? asArtist : parts.joined(separator: ", ")
    }

    nonisolated static func splitArtists(_ s: String) -> [String] {
        TextNormalize.splitArtists(s)
    }

    /// Union of AS and MR artist names when both describe the same song.
    func mergedArtist(as asArtist: String?, asTitle: String,
                      bundle: String) -> String? {
        let snap = snapshot?.effectiveBundleID == bundle ? snapshot : nil
        return Self.mergeArtists(asArtist: asArtist, asTitle: asTitle,
                                 mrArtist: snap?.artist, mrTitle: snap?.title)
    }
}
