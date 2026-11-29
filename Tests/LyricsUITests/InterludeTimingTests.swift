import Testing
import LyricsKit
@testable import LyricsUI

struct InterludeTimingTests {

    // MARK: - state()

    @Test func dotsFillAcrossTheGap() {
        // Gap [2000, 8000): three 2 s windows.
        let early = InterludeTiming.state(posMs: 2100, gapStartMs: 2000,
                                          gapEndMs: 8000)!
        #expect(early.lit == 0 && early.partial < 0.1 && early.alpha == 1)
        let mid = InterludeTiming.state(posMs: 5500, gapStartMs: 2000,
                                        gapEndMs: 8000)!
        #expect(mid.lit == 1 && mid.partial == 0.75)
        let late = InterludeTiming.state(posMs: 7500, gapStartMs: 2000,
                                         gapEndMs: 8000)!
        #expect(late.lit == 2 && late.partial == 0.75)
    }

    @Test func fadesOutBeforeNextLine() {
        // Last 300 ms of the gap ⇒ alpha ramps to 0.
        let s = InterludeTiming.state(posMs: 7850, gapStartMs: 2000,
                                      gapEndMs: 8000)!
        #expect(s.alpha == 0.5)
        #expect(InterludeTiming.state(posMs: 8000, gapStartMs: 2000,
                                      gapEndMs: 8000) == nil)
        #expect(InterludeTiming.state(posMs: 1999, gapStartMs: 2000,
                                      gapEndMs: 8000) == nil)
    }

    @Test func gapBelowMinimumYieldsNil() {
        #expect(InterludeTiming.state(posMs: 2500, gapStartMs: 1000,
                                      gapEndMs: 4500) == nil)  // 3.5 s
    }

    @Test func breathingStaysGentle() {
        for ms in stride(from: 2000.0, to: 8000.0, by: 137) {
            let s = InterludeTiming.state(posMs: ms, gapStartMs: 2000,
                                          gapEndMs: 8000)!
            #expect(s.breath > 0.9 && s.breath < 1.1)
        }
    }

    // MARK: - gapBefore / rows / anchor

    private func lines() -> [LyricLine] {
        // line0: 5000–7000, line1: 12000–14000 (5 s gap before it),
        // line2: 15000–17000 (1 s gap — no dots).
        [LyricLine(startMs: 5000, durationMs: 2000, text: "a"),
         LyricLine(startMs: 12000, durationMs: 2000, text: "b"),
         LyricLine(startMs: 15000, durationMs: 2000, text: "c")]
    }

    @Test func gapBeforeDetection() {
        let ls = lines()
        #expect(InterludeTiming.gapBefore(line: 0, lines: ls) == 5000)
        #expect(InterludeTiming.gapBefore(line: 1, lines: ls) == 5000)
        #expect(InterludeTiming.gapBefore(line: 2, lines: ls) == nil)
    }

    @Test func rowsInsertGapSlots() {
        let rows = ScrollDriver.rows(from: lines())
        // [gap(0,5000), line0, gap(7000,12000), line1, line2]
        #expect(rows.count == 5)
        #expect(rows[0].isGap && rows[0].startMs == 0
                && rows[0].endMs == 5000)
        #expect(rows[1].lineIndex == 0)
        #expect(rows[2].isGap && rows[2].startMs == 7000)
        #expect(rows[3].lineIndex == 1)
        #expect(rows[4].lineIndex == 2)
    }

    @Test func gapRowAnchorsDuringInterlude() {
        let d = ScrollDriver(), ls = lines()
        let rows = ScrollDriver.rows(from: ls)
        d.update(positionMs: 2500, rows: rows, lines: ls)
        #expect(d.anchorRow == 0)                  // dots before line 1
        d.update(positionMs: 5500, rows: rows, lines: ls)
        #expect(d.anchorRow == 1)                  // line 0 anchored
        d.update(positionMs: 9000, rows: rows, lines: ls)
        #expect(d.anchorRow == 2)                  // mid-song interlude
        d.update(positionMs: 16000, rows: rows, lines: ls)
        #expect(d.anchorRow == 4)                  // 1 s gap: no dots row
    }
}
