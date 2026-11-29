import Testing
import Foundation
@testable import LyricsUI

struct LongNoteTests {
    @Test func scaleBellsUpAndBack() {
        #expect(LongNote.scale(p: 0) == 1)
        #expect(LongNote.scale(p: 1) == 1)
        // Peak ~1.06 at the midpoint.
        let mid = LongNote.scale(p: 0.5)
        #expect(mid > 1.05 && mid < 1.07)
        // Smooth on the way up and down — monotonic halves.
        let up = [0.1, 0.2, 0.3, 0.4].map { LongNote.scale(p: $0) }
        #expect(up == up.sorted())
        let down = [0.6, 0.7, 0.8, 0.9].map { LongNote.scale(p: $0) }
        #expect(down == down.sorted().reversed())
    }

    @Test func glyphWavePeaksAtEdgeAndDecays() {
        // Peak ~3 pt when the fill edge is at the glyph.
        #expect(abs(LongNote.glyphWave(dx: 0) - 3) < 0.01)
        // Decays with distance; ~0 well past the wave.
        #expect(LongNote.glyphWave(dx: 30) < 0.4)
        #expect(LongNote.glyphWave(dx: 40) < 0.01)
        // Anticipation ahead of the edge is small.
        #expect(LongNote.glyphWave(dx: -11) < 1.2)
        // Symmetric-ish wave form.
        #expect(abs(LongNote.glyphWave(dx: 5)
                    - LongNote.glyphWave(dx: -5)) < 0.001)
    }

    @Test func glowRampClamps() {
        #expect(LongNote.glowRamp(p: 0) == 0)
        #expect(LongNote.glowRamp(p: 0.2) > 0.4)
        #expect(LongNote.glowRamp(p: 0.45) == 1)
        #expect(LongNote.glowRamp(p: 0.9) == 1)
        #expect(LongNote.glowRamp(p: -1) == 0)
    }
}
