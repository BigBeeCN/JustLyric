import Testing
import Foundation
@testable import LyricsUI

struct KaraokeStyleTests {

    @Test func codableRoundTrip() throws {
        var s = KaraokeStyle()
        s.fontSize = 42; s.featherPt = 8; s.liftPt = 3.5
        s.glowMinDurationMs = 1400; s.staggerMs = 45
        s.weightRaw = 2; s.activeAnchor = 0.4
        let data = try JSONEncoder().encode(s)
        let back = try JSONDecoder().decode(KaraokeStyle.self, from: data)
        #expect(back == s)
    }

    @Test func glowEligibilityByDuration() {
        let s = KaraokeStyle()   // default 1000 ms
        #expect(!s.glowEligible(durationMs: 999))
        #expect(s.glowEligible(durationMs: 1000))
        #expect(s.glowEligible(durationMs: 3200))
        var short = KaraokeStyle()
        short.glowMinDurationMs = 400
        #expect(short.glowEligible(durationMs: 400))
    }

    @Test func liftEasingCurve() {
        let s = KaraokeStyle()   // liftEaseMs 150
        #expect(s.liftProgress(elapsedMs: -50) == 0)
        #expect(s.liftProgress(elapsedMs: 0) == 0)
        let mid = s.liftProgress(elapsedMs: 75)
        #expect(mid == 0.75)              // ease-out quadratic: 1-(1-t)²
        #expect(s.liftProgress(elapsedMs: 150) == 1)
        #expect(s.liftProgress(elapsedMs: 9999) == 1)
        // Eased, never a jump: strictly increasing inside the window.
        var prev = -1.0
        for ms in stride(from: 0.0, through: 150.0, by: 10) {
            let p = s.liftProgress(elapsedMs: ms)
            #expect(p > prev)
            prev = p
        }
    }

    @Test func lineFillFade() {
        let s = KaraokeStyle()
        #expect(s.lineFill(elapsedMs: 0) == 0)
        #expect(s.lineFill(elapsedMs: 100) == 0.5)
        #expect(s.lineFill(elapsedMs: 200) == 1)
        #expect(s.lineFill(elapsedMs: 5000) == 1)
    }

    @Test func distanceBlurClamped() {
        var s = KaraokeStyle()
        s.inactiveBlurPerLine = 0.8; s.maxBlur = 6
        #expect(s.distanceBlur(0) == 0)
        #expect(s.distanceBlur(2) == 1.6)
        #expect(s.distanceBlur(100) == 6)   // clamped
    }
}
