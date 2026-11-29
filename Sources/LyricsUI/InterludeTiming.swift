import Foundation
import LyricsKit

/// Interlude-dots timing (P3b §5): during a lyric gap ≥ `minGapMs`
/// (including before the first line), three dots at the active anchor
/// fill one after another across the gap, then fade ~300 ms before the
/// next line. Pure timing — the view renders the dots.
public enum InterludeTiming {
    public static let minGapMs = 4000
    public static let fadeOutMs = 300

    public struct State: Equatable, Sendable {
        /// Dots fully lit (0…3).
        public var lit: Int
        /// Fill fraction of the dot currently lighting (0…1).
        public var partial: Double
        /// Overall opacity (1 until the last `fadeOutMs`).
        public var alpha: Double
        /// Breathing scale, ~±8 %, one slow cycle per ~2.4 s.
        public var breath: Double
    }

    /// Dot state at song position `posMs` inside a gap
    /// [gapStartMs, gapEndMs); nil outside the gap or gap < minGapMs.
    /// `offsetMs` shifts the song position (same point the per-track
    /// offset is applied).
    public static func state(posMs: Double, gapStartMs: Int,
                             gapEndMs: Int) -> State? {
        let gap = gapEndMs - gapStartMs
        guard gap >= minGapMs else { return nil }
        let t = posMs - Double(gapStartMs)
        guard t >= 0, t < Double(gap) else { return nil }
        // Three equal windows across the gap.
        let w = Double(gap) / 3
        let seg = min(2, Int(t / w))
        let partial = min(1, (t - Double(seg) * w) / w)
        // Fade out during the last fadeOutMs.
        let remain = Double(gap) - t
        let alpha = min(1, remain / Double(fadeOutMs))
        let breath = 1 + 0.08 * sin(t / 1000 * (2 * .pi / 2.4))
        return State(lit: seg, partial: partial,
                     alpha: alpha, breath: breath)
    }

    /// Gap in ms before line `i` (i == 0 ⇒ [0, start0]); nil if < min.
    public static func gapBefore(line i: Int,
                                 lines: [LyricLine]) -> Int? {
        guard i >= 0, i < lines.count else { return nil }
        let start = lines[i].startMs
        let end = i == 0 ? 0 : lines[i - 1].endMs
        return start - end >= minGapMs ? start - end : nil
    }
}
