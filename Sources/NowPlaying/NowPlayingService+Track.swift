import Foundation
import LyricsKit

/// Track identity: merge metadata variants of the same song in place (no
/// generation bump ⇒ no lyrics refetch); bump generation only for real
/// track changes.
@MainActor
extension NowPlayingService {

    func updateTrack(bundleID: String, title: String,
                     artist: String?, album: String?,
                     durationMs: Int?) {
        let ref = TrackRef(playerBundleID: bundleID, title: title,
                           artist: artist ?? "", album: album,
                           durationMs: durationMs)
        // Same song across players/metadata variants ⇒ merge in place:
        // update playerBundleID, keep the longer artist list, fill
        // album/duration — no generation bump, no refetch.
        if var existing = track, Self.sameSong(existing, ref) {
            existing.playerBundleID = ref.playerBundleID
            existing.title = ref.title
            if TextNormalize.splitArtists(ref.artist).count
                > TextNormalize.splitArtists(existing.artist).count {
                existing.artist = ref.artist
            }
            existing.album = ref.album ?? existing.album
            if ref.durationMs != nil { existing.durationMs = ref.durationMs }
            track = existing
            return
        }
        if ref.key != lastTrackKey {
            lastTrackKey = ref.key
            track = ref
            trackGeneration += 1
            pendingDiscontinuity = true
            sanitizer.reset()
            artwork.trackChanged(ref, generation: trackGeneration,
                                 paths: adapterPaths)
            onTrackChange?(ref, trackGeneration)
        }
    }

    /// Same song when normalized titles are equal, artist sets intersect
    /// (or either is empty) and durations match within 2 s (or unknown).
    /// Player bundle is deliberately ignored — the same song may switch
    /// players (Connect remote ↔ desktop claimant).
    nonisolated static func sameSong(_ a: TrackRef, _ b: TrackRef) -> Bool {
        let ta = TextNormalize.title(a.title)
        guard !ta.isEmpty, ta == TextNormalize.title(b.title)
        else { return false }
        let aa = TextNormalize.artistSet([a.artist])
        let ba = TextNormalize.artistSet([b.artist])
        guard aa.isEmpty || ba.isEmpty || !aa.isDisjoint(with: ba)
        else { return false }
        if let da = a.durationMs, let db = b.durationMs,
           abs(da - db) > 2_000 {
            return false
        }
        return true
    }
}
