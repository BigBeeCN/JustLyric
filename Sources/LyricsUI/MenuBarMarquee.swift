import Foundation
import LyricsKit

/// Pure math for the menu bar lyric: how far the horizontal offset must
/// pan so the fill edge stays inside the clamped status-item width.
public enum MenuBarMarquee {

    /// Fill progress 0…1 across the line's timed syllables — the edge
    /// position is `fraction × measuredTextWidth`. Whitespace separators
    /// inherit the previous syllable's state, matching the renderer.
    public static func fillFraction(
        line: LyricLine, positionMs: Double,
        lineFill: (Double) -> Double = { _ in 1 }) -> Double {
        let syls = line.syllables
        // Line-level line: no timed syllables ⇒ whole-line fade marker;
        // the edge sweeps the line.
        if !syls.contains(where: { $0.durationMs > 0 }) {
            let el = positionMs - Double(line.startMs)
            return el <= 0 ? 0 : min(max(lineFill(el), 0), 1)
        }
        let total = Double(syls.reduce(0) { $0 + max(1, $1.durationMs) })
        var done = 0.0, prevFull = true
        for s in syls {
            if s.durationMs <= 0 {
                if prevFull { done += 1 }   // separator after sung part
                continue
            }
            let el = positionMs - Double(s.startMs)
            let p = min(max(el / Double(s.durationMs), 0), 1)
            done += p * Double(s.durationMs)
            prevFull = p >= 1
        }
        return min(max(done / total, 0), 1)
    }

    /// Panned offset keeping the fill edge visible: center-ish at
    /// 60 % of the viewport, clamped to [0, textWidth − viewportWidth].
    public static func offset(fillX: Double, textWidth: Double,
                              viewportWidth: Double) -> Double {
        guard textWidth > viewportWidth else { return 0 }
        return min(max(fillX - 0.6 * viewportWidth, 0),
                   textWidth - viewportWidth)
    }

    /// Status-item length for a lyric string, clamped.
    public static func displayWidth(textWidth: Double,
                                    maxWidth: Double) -> Double {
        min(textWidth, maxWidth)
    }
}
