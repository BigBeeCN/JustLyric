import Foundation
import LyricsKit

/// Guards against MediaRemote's mis-paired (elapsed, timestamp) anchors —
/// findings from spikes/mediaremote RESULTS.md:
/// 1. rebadge: playing && rate>0 && previous anchor was also playing &&
///    |elapsed − prev.elapsed| ≤ 1 ms && anchorHost > prev.anchorHost ⇒ keep
///    previous anchor (return nil). paused→playing is always accepted:
///    a resume legitimately repeats the paused elapsed with a fresh timestamp.
/// 2. stale: elapsed == 0 && anchorHost ≤ prev.anchorHost ⇒ use receive time
///    as the anchor instead of the stale timestamp.
/// 3. otherwise accept the payload's own pair.
public struct AnchorSanitizer: Sendable {
    public private(set) var lastElapsed: Double?
    public private(set) var lastAnchorHost: Double?
    public private(set) var lastPlaying = false

    public init() {}

    /// Evaluate an incoming MR position. Returns the sample to apply, or nil
    /// when the payload is a rebadge and the current anchor should be kept.
    public mutating func evaluate(_ s: MRSnapshot) -> ClockSample? {
        guard let elapsed = s.elapsedSec, let anchorHost = s.anchorHost else {
            return nil
        }
        // Rule 2: elapsed=0 pinned to a stale timestamp — anchor at receive
        // time instead (track-restart marker, seen live in spike bench3).
        if elapsed == 0, let prevHost = lastAnchorHost, anchorHost <= prevHost {
            lastElapsed = elapsed
            lastAnchorHost = s.receivedHost
            lastPlaying = s.playing
            return ClockSample(position: elapsed, host: s.receivedHost,
                               rate: s.playbackRate, playing: s.playing)
        }
        // Rule 1: rebadge — same elapsed, refreshed timestamp while playing.
        if s.playing, s.playbackRate > 0, lastPlaying,
           let prevE = lastElapsed, let prevHost = lastAnchorHost,
           abs(elapsed - prevE) <= 0.001, anchorHost > prevHost {
            return nil
        }
        lastElapsed = elapsed
        lastAnchorHost = anchorHost
        lastPlaying = s.playing
        return ClockSample(position: elapsed, host: anchorHost,
                           rate: s.playbackRate, playing: s.playing)
    }

    public mutating func reset() {
        lastElapsed = nil
        lastAnchorHost = nil
        lastPlaying = false
    }
}
