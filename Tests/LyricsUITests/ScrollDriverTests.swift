import Testing
import Foundation
import LyricsKit
@testable import LyricsUI

private func doc() -> [LyricLine] {
    // 4 lines: 0–3s, 4–7s, 8–11s, 12–15s
    (0..<4).map {
        LyricLine(startMs: $0 * 4000, durationMs: 3000,
                  text: "line \($0)",
                  syllables: [Syllable(text: "w", startMs: $0 * 4000,
                                       durationMs: 3000)])
    }
}

struct ScrollDriverTests {

    @Test func activeAndNextIndices() {
        let d = ScrollDriver(), lines = doc()
        d.update(positionMs: -500, rows: ScrollDriver.rows(from: lines), lines: lines)   // before first line
        #expect(d.activeIndex == nil)
        #expect(d.nextIndex == 0)
        d.update(positionMs: 1000, rows: ScrollDriver.rows(from: lines), lines: lines)
        #expect(d.activeIndex == 0)
        #expect(d.nextIndex == 1)
        d.update(positionMs: 3500, rows: ScrollDriver.rows(from: lines), lines: lines)   // gap between 0 and 1
        #expect(d.activeIndex == 0)
        #expect(d.nextIndex == 1)
        d.update(positionMs: 16000, rows: ScrollDriver.rows(from: lines), lines: lines)  // past the end
        #expect(d.activeIndex == 3)
        #expect(d.nextIndex == nil)
    }

    @Test func leadInWindow() {
        let d = ScrollDriver(), lines = doc()
        // Line 1 starts at 4000; lead-in is 300 ms → live at ≥3700.
        d.update(positionMs: 3600, rows: ScrollDriver.rows(from: lines), lines: lines)
        #expect(d.leadInIndex == nil)
        d.update(positionMs: 3750, rows: ScrollDriver.rows(from: lines), lines: lines)
        #expect(d.leadInIndex == 1)
        d.update(positionMs: 4100, rows: ScrollDriver.rows(from: lines), lines: lines)
        #expect(d.activeIndex == 1)
        #expect(d.leadInIndex == nil)  // 8000−4100 = 3900 > 300
    }

    @Test func followShiftAnchorsActiveLine() {
        let d = ScrollDriver(), lines = doc()
        var style = KaraokeStyle()
        style.activeAnchor = 0.3; style.lineSpacing = 10
        d.heights.fallback = 44
        d.update(positionMs: 9000, rows: ScrollDriver.rows(from: lines), lines: lines)   // active = 2
        let shift = d.followShift(viewportH: 600, style: style)
        // pad = 300; top(2) = (44+10)*2 = 108; center = 108+22 = 130
        // shift = 600*0.3 - 300 - 130 = -250
        #expect(shift == -250)
    }

    @Test func cascadeDelay() {
        let d = ScrollDriver(), lines = doc()
        var style = KaraokeStyle(); style.staggerMs = 30
        d.update(positionMs: 9000, rows: ScrollDriver.rows(from: lines), lines: lines)   // active = 2
        #expect(d.cascadeDelay(for: 2, style: style) == 0)
        #expect(d.cascadeDelay(for: 4, style: style) == 0.06)
        #expect(d.cascadeDelay(for: 0, style: style) == 0.06)
    }

    /// The staggered cascade is allowed ONLY for a forward +1 line
    /// advance; seeks (backward or forward jumps), the first anchor,
    /// layout re-measures, wheel scrolls and resets all move every
    /// row together (P3c-1 round 2 — staggered non-forward moves
    /// overlapped rows).
    @Test func cascadeOnlyOnForwardAdvance() {
        let d = ScrollDriver(), lines = doc()
        // Shorten the post-layout suppression window so the test can
        // exercise forward advances right after a layout change.
        d.cascadeSuppressSec = 0.001
        let rows = ScrollDriver.rows(from: lines)
        var style = KaraokeStyle(); style.staggerMs = 30

        d.update(positionMs: 1000, rows: rows, lines: lines)   // first anchor
        #expect(!d.cascade)
        #expect(d.rowDelay(for: 0, style: style) == 0)

        d.update(positionMs: 5000, rows: rows, lines: lines)   // +1 advance
        #expect(d.cascade)
        #expect(d.rowDelay(for: 0, style: style) == 0.03)      // 1 above anchor
        #expect(d.rowDelay(for: 1, style: style) == 0)

        d.update(positionMs: 2000, rows: rows, lines: lines)   // backward seek
        #expect(!d.cascade)
        #expect(d.rowDelay(for: 3, style: style) == 0)

        d.update(positionMs: 13000, rows: rows, lines: lines)  // forward jump +3
        #expect(!d.cascade)

        d.update(positionMs: 9000, rows: rows, lines: lines)   // back to 2
        Thread.sleep(forTimeInterval: 0.01)                    // window passed
        d.update(positionMs: 13000, rows: rows, lines: lines)  // +1 → cascade
        #expect(d.cascade)
        d.noteLayoutChange()                                   // font/width/toggle
        #expect(!d.cascade)

        // An advance inside the suppression window does NOT cascade.
        d.update(positionMs: 9000, rows: rows, lines: lines)
        d.noteLayoutChange()
        d.update(positionMs: 13000, rows: rows, lines: lines)
        #expect(!d.cascade)

        Thread.sleep(forTimeInterval: 0.01)
        d.update(positionMs: 9000, rows: rows, lines: lines)
        d.update(positionMs: 13000, rows: rows, lines: lines)  // +1 → cascade
        #expect(d.cascade)
        d.wheel(deltaY: 40, viewportH: 600, style: style)      // manual scroll
        #expect(!d.cascade)

        let d2 = ScrollDriver()
        d2.update(positionMs: 1000, rows: rows, lines: lines)
        d2.update(positionMs: 5000, rows: rows, lines: lines)
        #expect(d2.cascade)
        d2.noteRemeasure()                                     // row re-measured
        #expect(!d2.cascade)

        let d3 = ScrollDriver()
        d3.update(positionMs: 1000, rows: rows, lines: lines)
        d3.update(positionMs: 5000, rows: rows, lines: lines)
        #expect(d3.cascade)
        d3.reset()                                             // doc change
        #expect(!d3.cascade)
    }

    @Test func wheelPausesThenResumesFollow() {
        let d = ScrollDriver(), lines = doc()
        var style = KaraokeStyle()
        style.manualPauseSec = 3
        d.update(positionMs: 1000, rows: ScrollDriver.rows(from: lines), lines: lines)
        d.heights.update(0, 44)
        let before = d.displayedShift(viewportH: 600, style: style)
        d.wheel(deltaY: 120, viewportH: 600, style: style)
        #expect(d.paused)
        // Displayed shift moved by the wheel delta.
        #expect(d.displayedShift(viewportH: 600, style: style) != before)
        // Follow stays frozen while paused even if the active line moves.
        d.update(positionMs: 9000, rows: ScrollDriver.rows(from: lines), lines: lines)
        #expect(d.paused)
        // Can't time-travel the wheel date — force resume by shrinking
        // the pause window is not possible post-hoc; verify the math via
        // a fresh driver whose style has a tiny pause and a slept wheel.
        let d2 = ScrollDriver()
        var fast = KaraokeStyle(); fast.manualPauseSec = 0.05
        d2.update(positionMs: 1000, rows: ScrollDriver.rows(from: lines), lines: lines)
        d2.wheel(deltaY: 80, viewportH: 600, style: fast)
        #expect(d2.paused)
        Thread.sleep(forTimeInterval: 0.08)
        d2.maybeResume(style: fast)
        #expect(!d2.paused)
    }
}
