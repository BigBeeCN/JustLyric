import SwiftUI
import LyricsKit

/// Per-syllable timing carried through a Text run (readable per slice via
/// `slice[KaraokeAttribute.self]`).
public struct KaraokeTiming: Hashable, Sendable, Codable {
    public var startMs: Int
    public var durationMs: Int
    /// 0 ⇒ whole-line state (line-level lyrics, whitespace separators).
    public var isTimed: Bool { durationMs > 0 }
    public var endMs: Int { startMs + durationMs }
}

public struct KaraokeAttribute: TextAttribute {
    public var timing: KaraokeTiming
}

/// Marker written into `KaraokeTiming.durationMs` for line-level lines:
/// whole line lights at `startMs` with a short fade (no word timing).
public let lineLevelTiming = -1

/// One concatenated Text, one interpolated segment per syllable, each
/// carrying its timing. Interpolation (not deprecated `Text + Text`)
/// preserves customAttribute runs — verified by
/// TextInterpolationTests.
public func karaokeText(_ line: LyricLine) -> Text {
    // Line-level line: single segment lighting at the line start.
    if !line.syllables.contains(where: { $0.durationMs > 0 }) {
        return Text(verbatim: line.text.isEmpty ? " " : line.text)
            .customAttribute(KaraokeAttribute(
                timing: KaraokeTiming(startMs: line.startMs,
                                      durationMs: lineLevelTiming)))
    }
    var out = Text(verbatim: "")
    for syl in line.syllables {
        let seg = Text(verbatim: syl.text)
            .customAttribute(KaraokeAttribute(
                timing: KaraokeTiming(
                    startMs: syl.startMs,
                    durationMs: syl.durationMs)))
        out = Text("\(out)\(seg)")
    }
    return out
}
