import Testing
@testable import LyricsKit

struct PlaybackClockTests {
    private func sample(_ pos: Double, _ host: Double, playing: Bool = true,
                        rate: Double = 1, disc: Bool = false) -> ClockSample {
        ClockSample(position: pos, host: host, rate: rate,
                    playing: playing, isDiscontinuity: disc)
    }

    @Test func extrapolationAtRate1And2() {
        var c = PlaybackClock()
        c.apply(sample: sample(10, 100))
        #expect(c.position(atHost: 105) == 15)
        var c2 = PlaybackClock()
        c2.apply(sample: sample(10, 100, rate: 2))
        #expect(c2.position(atHost: 105) == 20)
    }

    @Test func pauseFreezesAndResumeContinues() {
        var c = PlaybackClock()
        c.apply(sample: sample(10, 100))
        c.apply(sample: sample(11, 101, playing: false))
        #expect(c.position(atHost: 110) == 11)   // frozen
        c.apply(sample: sample(11, 120))          // resume later, same position
        #expect(c.position(atHost: 121) == 12)
    }

    @Test func largeErrorRebasesInstantly() {
        var c = PlaybackClock()
        c.apply(sample: sample(10, 100))
        c.apply(sample: sample(12.5, 101))        // error +1.5 s > 0.3 → jump
        #expect(c.position(atHost: 101) == 12.5)
        #expect(abs(c.correction) < 1e-9)
    }

    @Test func smallErrorConvergesWithin1_2s() {
        var c = PlaybackClock()
        c.apply(sample: sample(10, 100))
        c.apply(sample: sample(11.04, 101))       // +40 ms ahead
        #expect(c.position(atHost: 101) == 11.0)  // continuity, no jump
        // converged by host 102.2 — error ≈ 0 vs a steady +40ms source
        let truth = 11.04 + (102.2 - 101)
        #expect(abs(c.position(atHost: 102.2) - truth) < 0.002)
    }

    @Test func negativeErrorConvergesWithoutGoingBackward() {
        var c = PlaybackClock()
        c.apply(sample: sample(10, 100))
        c.apply(sample: sample(10.96, 101))       // clock was 40 ms ahead
        var prev = c.position(atHost: 101)
        for i in 1...20 {
            let p = c.position(atHost: 101 + Double(i) / 10)
            #expect(p >= prev - 1e-9)
            prev = p
        }
        let truth = 10.96 + (102.5 - 101)
        #expect(abs(c.position(atHost: 102.5) - truth) < 0.002)
    }

    @Test func jittery1HzSamplesNeverDecrease() {
        var c = PlaybackClock()
        var truth = 10.0
        c.apply(sample: sample(truth, 0))
        var prev = c.position(atHost: 0)
        var maxErr = 0.0
        var rng = SystemRandomNumberGenerator()
        for tick in 1...120 {
            truth += 1
            let jitter = Double.random(in: -0.030...0.030, using: &rng)
            c.apply(sample: sample(truth + jitter, Double(tick)))
            for sub in stride(from: 0.0, through: 0.9, by: 0.1) {
                let host = Double(tick) + sub
                let p = c.position(atHost: host)
                #expect(p >= prev - 1e-9)
                prev = p
                if sub == 0.0 {
                    maxErr = max(maxErr, abs(p - truth))
                }
            }
        }
        #expect(maxErr < 0.060)
    }

    @Test func discontinuityRebasesEvenWithSmallError() {
        var c = PlaybackClock()
        c.apply(sample: sample(10, 100))
        c.apply(sample: sample(11.05, 101, disc: true))  // tiny error but new track
        #expect(c.position(atHost: 101) == 11.05)
        #expect(abs(c.correction) < 1e-9)
    }
}
