import Foundation
import LyricsKit

/// The AS sample path for Spotify/Music in normal mode — the persistent
/// helper's in-script midpoint is the position authority for supported
/// players (MR anchors carry per-anchor bias).
@MainActor
extension NowPlayingService {
    func applyASSample(_ s: ASSample, bundle: String) {
        diagnostics.lastASRTTMs = s.rtt * 1000
        diagnostics.lastAeRTTMs = s.aeRTT * 1000
        diagnostics.lastMidBiasMs = s.midBias * 1000
        playing = s.playing
        lastASBundle = bundle
        lastASPlaying = s.playing
        if let id = s.trackID { lastASTrackID = id }
        // AS is the authoritative source for Spotify/Music — including track
        // identity: MR emits ~1 s late and skips emits entirely on
        // same-track restarts, so AS must drive change detection here.
        diagnostics.lastASArtist = s.artist
        diagnostics.lastMRArtist =
            snapshot?.effectiveBundleID == bundle ? snapshot?.artist : nil
        if let title = s.title {
            updateTrack(bundleID: bundle, title: title,
                        artist: mergedArtist(as: s.artist, asTitle: title,
                                             bundle: bundle),
                        album: s.album, durationMs: s.durationMs)
        }
        // Spotify artwork URL arrives with the poll (~50 ms behind the
        // track change) — forward it so the artwork fetch can start.
        if let u = s.artworkUrl {
            artwork.noteURL(u, trackGeneration: trackGeneration)
        }
        if let v = s.volume { volume = v }
        // Diagnostic: MR extrapolated position vs AS truth.
        if let snap = snapshot, let mp = snap.position(atHost: s.host) {
            diagnostics.mrMinusASMs = (mp - s.position) * 1000
            if let ah = snap.anchorHost {
                diagnostics.mrAnchorAgeMs = (s.host - ah) * 1000
            }
        }
        var sample = ClockSample(position: s.position, host: s.host,
                                 rate: s.playing ? 1.0 : 0.0,
                                 playing: s.playing)
        sample.isDiscontinuity = consumeDiscontinuity()
        applySample(sample)
    }
}
