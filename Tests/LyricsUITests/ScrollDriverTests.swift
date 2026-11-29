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
