import Foundation

// MARK: - Line / syllable model

struct KaraokeSyllable {
    var text: String
    var startMs: Int     // global timeline
    var durationMs: Int
    var endMs: Int { startMs + durationMs }
}

struct KaraokeLine {
    var syllables: [KaraokeSyllable]
    var gapAfterMs: Int = 1200   // pause after line before next starts
    var startMs: Int { syllables.first?.startMs ?? 0 }
    var endMs: Int { syllables.last?.endMs ?? 0 }
    var text: String { syllables.map(\.text).joined() }
}

enum Fixture {

    /// Builds a syllable-timed line starting at `t0`, distributing `durs`
    /// per syllable; returns the line plus the next free timestamp.
    static func line(_ texts: [String], startAt t0: Int,
                     durations durs: [Int], gapAfter: Int = 1200) -> KaraokeLine {
        var t = t0
        var syls: [KaraokeSyllable] = []
        for (i, txt) in texts.enumerated() {
            let d = i < durs.count ? durs[i] : durs.last ?? 300
            syls.append(KaraokeSyllable(text: txt, startMs: t, durationMs: d))
            t += d
        }
        return KaraokeLine(syllables: syls, gapAfterMs: gapAfter)
    }

    /// English line.
    static var english: KaraokeLine {
        line(["Shape ", "of ", "you, ", "we ", "push ", "and ", "pull ",
              "like ", "a ", "mag", "net ", "do"],
             startAt: 500,
             durations: [420, 210, 520, 300, 480, 210, 650, 260, 700, 330, 300, 500])
    }

    /// CJK line (per-character timing from the qrc fixture style).
    static var cjk: KaraokeLine {
        line(["故事", "的", "小", "黄花", "，", "从", "出生", "那年", "就", "飘着"],
             startAt: 500,
             durations: [520, 300, 340, 640, 200, 360, 560, 480, 300, 900])
    }

    /// Long English line that wraps to two visual lines at typical widths.
    static var wrapped: KaraokeLine {
        line(["I'm ", "in ", "love ", "with ", "your ", "body, ",
              "and ", "last ", "night ", "you ", "were ", "in ", "my ", "room, ",
              "and ", "now ", "my ", "bedsheets ", "smell ", "like ", "you"],
             startAt: 500,
             durations: [260, 180, 320, 240, 340, 620, 220, 240, 420, 220,
                         280, 200, 280, 640, 240, 300, 300, 460, 360, 240, 800])
    }

    /// The three showcase lines (EN / CJK / wrapped) back-to-back.
    static var showcase: [KaraokeLine] {
        var out: [KaraokeLine] = []
        var t = 500
        for proto in [english, cjk, wrapped] {
            var l = proto
            let dt = t - l.startMs
            l.syllables = l.syllables.map {
                KaraokeSyllable(text: $0.text, startMs: $0.startMs + dt,
                                durationMs: $0.durationMs)
            }
            out.append(l)
            t = l.endMs + l.gapAfterMs
        }
        return out
    }

    /// 12 lines for the stress scene (cycle of the three shapes).
    static var stress: [KaraokeLine] {
        var out: [KaraokeLine] = []
        var t = 500
        let protos = [english, cjk, wrapped]
        for i in 0..<12 {
            var l = protos[i % protos.count]
            let dt = t - l.startMs
            l.syllables = l.syllables.map {
                KaraokeSyllable(text: $0.text, startMs: $0.startMs + dt,
                                durationMs: $0.durationMs)
            }
            l.gapAfterMs = 800
            out.append(l)
            t = l.endMs + l.gapAfterMs
        }
        return out
    }
}

// MARK: - Fake playback clock

/// Monotonic looping clock over the whole line set.
final class FakeClock {
    let start: ContinuousClock.Instant
    let loopMs: Double

    init(loopMs: Int) {
        self.start = .now
        self.loopMs = Double(loopMs)
    }

    var positionMs: Double {
        let d = start.duration(to: .now)
        let ms = Double(d.components.seconds) * 1000
            + Double(d.components.attoseconds) / 1e15
        return loopMs > 0 ? ms.truncatingRemainder(dividingBy: loopMs) : ms
    }
}
