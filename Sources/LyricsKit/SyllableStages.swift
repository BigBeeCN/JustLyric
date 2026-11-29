import Foundation

/// Per-line syllable stages, ported from ~/Projects/Test/1
/// (LyricsTiming.swift looksEvenlySplit/clipHolds) and ~/Projects/Test/3
/// (SyllableStages.swift merge). No timing is ever synthesized — stages only
/// merge syllables, clip tails, or drop fake grids.
public enum SyllableStages {

    /// Merge adjacent non-CJK syllables into one word when the first doesn't
    /// end with whitespace, the second doesn't start with whitespace, and
    /// both contain a letter/digit (YRC/KRC split English into letters).
    /// Pure-space syllables stay as separators; joined text is unchanged.
    public static func mergeLatinWords(_ syls: [Syllable]) -> [Syllable] {
        guard syls.count > 1 else { return syls }
        var merged: [Syllable] = []
        var current = syls[0]
        for next in syls.dropFirst() {
            let prevEndsNonSpace =
                current.text.last.map { !$0.isWhitespace } ?? false
            let nextStartsNonSpace =
                next.text.first.map { !$0.isWhitespace } ?? false
            let bothNonCJK = !containsCJK(current.text)
                && !containsCJK(next.text)
            let prevHasAlnum = current.text.contains {
                $0.isLetter || $0.isNumber }
            let nextHasAlnum = next.text.contains {
                $0.isLetter || $0.isNumber }
            if prevEndsNonSpace, nextStartsNonSpace, bothNonCJK,
               prevHasAlnum, nextHasAlnum {
                let end = max(current.endMs, next.endMs)
                let start = min(current.startMs, next.startMs)
                current = Syllable(text: current.text + next.text,
                                   startMs: start, durationMs: end - start)
            } else {
                merged.append(current)
                current = next
            }
        }
        merged.append(current)
        return merged
    }

    /// 起点几乎等差、时长几乎一样：多半是按词数把整句切开，不能当唱点。
    /// ≥6 syllables, ≥3 positive steps, mean step > 40 ms, stdev/mean < 0.03
    /// (machine grids are <0.03; human timing starts ≈0.05, rap 0.08–0.2).
    public static func looksEvenlySplit(_ syls: [Syllable]) -> Bool {
        guard syls.count >= 6 else { return false }
        let steps = zip(syls, syls.dropFirst())
            .map { $1.startMs - $0.startMs }.filter { $0 > 0 }
        guard steps.count >= 3 else { return false }
        let mean = Double(steps.reduce(0, +)) / Double(steps.count)
        guard mean > 40 else { return false }
        let variance = steps.map {
            let d = Double($0) - mean
            return d * d
        }.reduce(0, +) / Double(steps.count)
        return sqrt(variance) / mean < 0.03
    }

    /// 字的结束若拖到下一个字的起点，句中停顿会被当成还在唱。
    /// Cap over-long tails at max(median step, 180 ms) when dur > cap·1.6
    /// and > 350 ms.
    public static func clipHolds(_ syls: [Syllable]) -> [Syllable] {
        guard syls.count >= 2 else { return syls }
        let intervals = zip(syls, syls.dropFirst())
            .map { $1.startMs - $0.startMs }.filter { $0 > 0 }
        guard intervals.count >= 2 else { return syls }
        let med = intervals.sorted()[intervals.count / 2]
        let cap = max(med, 180)
        return syls.map { s in
            var c = s
            if c.durationMs > cap * 8 / 5, c.durationMs > 350 {
                c.durationMs = cap
            }
            return c
        }
    }

    static func containsCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains { $0.value >= 0x2E80 }
    }
}
