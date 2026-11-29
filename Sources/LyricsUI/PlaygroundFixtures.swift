import Foundation
import LyricsKit

/// Synthetic fixture documents for the Playground (⌘⇧P) — all text
/// invented, no real lyrics (P3a §3). Build via `doc(kind:)`.
public enum PlaygroundFixture: String, CaseIterable, Sendable {
    case enWordLevel, cjkWordLevel, wrapped, rap, lineLevelOnly,
         longNotes, translated, bgVocal, subLine, duet, interlude, qrcShape

    public var title: String {
        switch self {
        case .enWordLevel: "English word-level"
        case .cjkWordLevel: "CJK word-level"
        case .wrapped: "Wrapped long line"
        case .rap: "Fast rap"
        case .lineLevelOnly: "Line-level only"
        case .longNotes: "Long held notes (glow)"
        case .translated: "Mixed + translations"
        case .bgVocal: "Background vocals"
        case .subLine: "Sub-line bg vocals"
        case .duet: "Duet (two agents)"
        case .interlude: "Interlude dots"
        case .qrcShape: "Real QRC shape"
        }
    }

    /// Build a line from (word, durationMs) pairs; spaces are
    /// duration-0 separators inheriting the neighbor state.
    static func line(start: Int, words: [(String, Int)],
                     gapAfterMs: Int = 300,
                     translation: String? = nil) -> LyricLine {
        var syls: [Syllable] = []
        var t = start
        for (w, d) in words {
            syls.append(Syllable(text: w, startMs: t, durationMs: d))
            t += d
            syls.append(Syllable(text: " ", startMs: t, durationMs: 0))
        }
        if !syls.isEmpty { syls.removeLast() }
        let text = words.map(\.0).joined(separator: " ")
        return LyricLine(startMs: start, durationMs: t - start,
                         text: text, syllables: syls,
                         translation: translation)
    }

    /// Real QRC cleaner shape: the trailing space is INSIDE the timed
    /// syllable (its duration includes the gap), not a duration-0
    /// separator — unlike `line`. YRC/KRC still emit separators, so both
    /// shapes must be exercised.
    static func realLine(start: Int, words: [(String, Int)],
                         gapAfterMs: Int = 300,
                         translation: String? = nil) -> LyricLine {
        var syls: [Syllable] = []
        var t = start
        for (i, w) in words.enumerated() {
            let (word, d) = w
            syls.append(Syllable(text: word + (i < words.count - 1 ? " " : ""),
                                 startMs: t, durationMs: d))
            t += d
        }
        let text = words.map(\.0).joined(separator: " ")
        return LyricLine(startMs: start, durationMs: t - start,
                         text: text, syllables: syls,
                         translation: translation)
    }

    static func plainLines(start: Int, _ texts: [String],
                           dur: Int = 3500, gap: Int = 600) -> [LyricLine] {
        var t = start, out: [LyricLine] = []
        for s in texts {
            out.append(LyricLine(startMs: t, durationMs: dur, text: s))
            t += dur + gap
        }
        return out
    }

    public func doc() -> LyricsDocument {
        var t = 2000
        // Re-time the line to start at `t` (lines below are authored
        // with start 0 so only relative word timing matters).
        func next(_ l: LyricLine, gap: Int = 500) -> LyricLine {
            let delta = t - l.startMs
            var nl = l
            nl.startMs += delta
            nl.syllables = nl.syllables.map {
                var s = $0; s.startMs += delta; return s }
            t = nl.endMs + gap
            return nl
        }
        switch self {
        case .enWordLevel:
            let lines = [
                Self.line(start: t, words: [
                    ("midnight", 480), ("city", 320), ("lights", 600),
                    ("are", 200), ("fading", 700), ("slow", 900)]),
                Self.line(start: 0, words: [
                    ("we", 220), ("keep", 340), ("driving", 560),
                    ("through", 280), ("the", 160), ("static", 800)]),
                Self.line(start: 0, words: [
                    ("your", 300), ("voice", 450), ("a", 120),
                    ("signal", 520), ("in", 180), ("the", 150),
                    ("noise", 950)]),
                Self.line(start: 0, words: [
                    ("hold", 500), ("the", 200), ("line", 1200)]),
                Self.line(start: 0, words: [
                    ("midnight", 480), ("city", 320), ("lights", 600),
                    ("are", 200), ("coming", 650), ("home", 1000)]),
            ]
            var built: [LyricLine] = []
            for l in lines { built.append(next(l)) }
            return LyricsDocument(lines: built, syncLevel: .syllable)
        case .cjkWordLevel:
            func cjk(_ chars: [(String, Int)], start: Int) -> LyricLine {
                var syls: [Syllable] = [], tt = start
                for (c, d) in chars {
                    syls.append(Syllable(text: c, startMs: tt, durationMs: d))
                    tt += d
                }
                return LyricLine(startMs: start, durationMs: tt - start,
                                 text: chars.map(\.0).joined(),
                                 syllables: syls)
            }
            let built = [
                cjk([("夜", 400), ("色", 400), ("降", 300), ("临", 500),
                     ("在", 300), ("街", 400), ("角", 800)], start: t),
                cjk([("灯", 350), ("火", 350), ("依", 400), ("旧", 450),
                     ("为", 300), ("谁", 400), ("亮", 900)], start: 0),
                cjk([("风", 500), ("吹", 450), ("散", 400), ("了", 300),
                     ("昨", 450), ("天", 1000)], start: 0),
                cjk([("心", 400), ("跳", 400), ("慢", 500), ("慢", 500),
                     ("回", 600), ("响", 1100)], start: 0),
            ]
            var out: [LyricLine] = []
            for l in built { out.append(next(l)) }
            return LyricsDocument(lines: out, syncLevel: .syllable)
        case .wrapped:
            let built = [
                Self.line(start: t, words: [
                    ("short", 300), ("line", 500)]),
                Self.line(start: 0, words: [
                    ("this", 320), ("is", 160), ("a", 120), ("very", 300),
                    ("long", 380), ("synthetic", 420), ("lyric", 360),
                    ("line", 340),
                    // Over-wide token: splits mid-syllable at the wrap —
                    // exercises the cross-run single-fill-edge path.
                    ("supercalifragilisticexpialidociousupercalifragilistic", 1400),
                    ("that", 200), ("keeps", 300),
                    ("going", 400), ("and", 180), ("going", 400),
                    ("and", 180), ("wraps", 420), ("across", 380),
                    ("three", 400), ("visual", 400), ("lines", 900)]),
                Self.line(start: 0, words: [
                    ("then", 280), ("back", 340), ("to", 180),
                    ("short", 350), ("again", 700)]),
            ]
            var out: [LyricLine] = []
            for l in built { out.append(next(l)) }
            return LyricsDocument(lines: out, syncLevel: .syllable)
        case .rap:
            var words: [(String, Int)] = []
            let w = ["run", "it", "back", "to", "the", "top", "never",
                     "let", "the", "momentum", "drop", "keep", "it",
                     "moving", "nonstop"]
            for (i, s) in w.enumerated() {
                words.append((s, i == w.count - 1 ? 220 : 120))
            }
            let built = [
                Self.line(start: t, words: words),
                Self.line(start: 0, words: [
                    ("slower", 500), ("line", 600), ("after", 350),
                    ("that", 250), ("burst", 800)]),
                Self.line(start: 0, words: [
                    ("and", 160), ("one", 200), ("more", 240),
                    ("quick", 140), ("fire", 160), ("round", 180),
                    ("before", 200), ("the", 140), ("calm", 700)]),
            ]
            var out: [LyricLine] = []
            for l in built { out.append(next(l)) }
            return LyricsDocument(lines: out, syncLevel: .syllable)
        case .lineLevelOnly:
            return LyricsDocument(
                lines: Self.plainLines(start: t, [
                    "Every line lights as a whole",
                    "no invented word timing here",
                    "just a short fade at the start",
                    "the honest way for LRC lyrics",
                    "and the last one lingers on",
                ]), syncLevel: .line)
        case .longNotes:
            let built = [
                Self.line(start: t, words: [
                    ("hold", 2500), ("this", 300), ("note", 1800)]),
                Self.line(start: 0, words: [
                    ("breathe", 300), ("in", 2200), ("breathe", 400),
                    ("out", 1500)]),
                Self.line(start: 0, words: [
                    ("quick", 150), ("quick", 150), ("then", 200),
                    ("staaay", 3200)]),
            ]
            var out: [LyricLine] = []
            for l in built { out.append(next(l)) }
            return LyricsDocument(lines: out, syncLevel: .syllable)
        case .translated:
            let built = [
                Self.line(start: t, words: [
                    ("walking", 400), ("through", 250), ("the", 150),
                    ("neon", 500), ("rain", 900)],
                          translation: "走过霓虹雨中"),
                Self.line(start: 0, words: [
                    ("every", 300), ("drop", 250), ("a", 120),
                    ("tiny", 350), ("mirror", 800)],
                          translation: "每一滴都是小镜子"),
                Self.line(start: 0, words: [
                    ("still", 400), ("I", 150), ("find", 400),
                    ("my", 200), ("way", 1200)],
                          translation: "我依然找到方向"),
            ]
            var out: [LyricLine] = []
            for l in built { out.append(next(l)) }
            return LyricsDocument(lines: out, syncLevel: .syllable)
        case .bgVocal:
            let built = [
                Self.line(start: t, words: [
                    ("sing", 400), ("the", 180), ("chorus", 500),
                    ("loud", 700)]),
                Self.line(start: 0, words: [
                    ("(echoes", 350), ("in", 150), ("the", 150),
                    ("back)", 800)]),
                Self.line(start: 0, words: [
                    ("main", 400), ("vocal", 350), ("takes", 300),
                    ("over", 900)]),
                Self.line(start: 0, words: [
                    ("（和声", 500), ("轻", 300), ("轻", 300),
                    ("回响）", 900)]),
                Self.line(start: 0, words: [
                    ("final", 400), ("line", 300), ("here", 1200)]),
            ]
            var out: [LyricLine] = []
            for l in built { out.append(next(l)) }
            return LyricsDocument(lines: out, syncLevel: .syllable)
        case .subLine:
            // Lines carrying cleaner-style subLines: a timed bg-vocal
            // tail overlapping the main line, rendered smaller/dimmer
            // underneath with its own word fill.
            let built = [
                Self.line(start: t, words: [
                    ("call", 450), ("me", 250), ("by", 200),
                    ("your", 350), ("name", 1100)]),
                Self.line(start: 0, words: [
                    ("every", 400), ("echo", 350), ("answers", 500),
                    ("back", 900)]),
                Self.line(start: 0, words: [
                    ("softly", 500), ("now", 300), ("the", 200),
                    ("last", 400), ("light", 1400)]),
            ]
            var out: [LyricLine] = []
            for (i, l) in built.enumerated() {
                var nl = next(l)
                if i == 0 {
                    // subLine overlapping the tail of the main line.
                    var syls: [Syllable] = []
                    var st = nl.startMs + 1200
                    for (w, d) in [("oh", 500), ("yes", 700)] {
                        syls.append(Syllable(text: w, startMs: st,
                                             durationMs: d))
                        st += d
                        syls.append(Syllable(text: " ", startMs: st,
                                             durationMs: 0))
                    }
                    syls.removeLast()
                    nl.subLine = SubLine(
                        text: "oh yes", syllables: syls,
                        startMs: nl.startMs + 1200,
                        durationMs: 1200)
                }
                if i == 1 {
                    nl.subLine = SubLine(
                        text: "answers back",
                        startMs: nl.startMs + 600, durationMs: 1000)
                }
                out.append(nl)
            }
            return LyricsDocument(lines: out, syncLevel: .syllable)
        case .duet:
            let built = [
                (Self.line(start: t, words: [
                    ("she", 300), ("sings", 400), ("the", 200),
                    ("first", 450), ("line", 900)]), Agent.primary),
                (Self.line(start: 0, words: [
                    ("he", 300), ("answers", 450), ("from", 250),
                    ("the", 200), ("right", 1000)]), Agent.secondary),
                (Self.line(start: 0, words: [
                    ("back", 350), ("to", 200), ("her", 300),
                    ("again", 800)]), Agent.primary),
                (Self.line(start: 0, words: [
                    ("both", 400), ("voices", 500), ("meet", 350),
                    ("here", 1100)]), nil),
            ]
            var out: [LyricLine] = []
            for (l, a) in built {
                var nl = next(l)
                nl.agent = a
                if a == .secondary {
                    nl.subLine = SubLine(
                        text: "from the right",
                        startMs: nl.startMs + 500, durationMs: 900)
                }
                out.append(nl)
            }
            return LyricsDocument(lines: out, syncLevel: .syllable)
        case .interlude:
            // First line starts ≥4 s in (dots before line 1), then a
            // 6 s silence mid-song and another before the last line.
            var out: [LyricLine] = []
            var tl = 5000
            func at(_ l: LyricLine, gap: Int) -> LyricLine {
                let delta = tl - l.startMs
                var nl = l
                nl.startMs += delta
                nl.syllables = nl.syllables.map {
                    var s = $0; s.startMs += delta; return s }
                tl = nl.endMs + gap
                return nl
            }
            out.append(at(Self.line(start: 0, words: [
                ("first", 400), ("verse", 400), ("lands", 800)]),
                gap: 6000))
            out.append(at(Self.line(start: 0, words: [
                ("after", 350), ("the", 150), ("break", 500),
                ("we", 200), ("return", 900)]), gap: 1500))
            out.append(at(Self.line(start: 0, words: [
                ("short", 300), ("line", 400), ("then", 500)]),
                gap: 7000))
            out.append(at(Self.line(start: 0, words: [
                ("final", 450), ("moment", 500), ("arrives", 1100)]),
                gap: 500))
            return LyricsDocument(lines: out, syncLevel: .syllable)
        case .qrcShape:
            let built = [
                Self.realLine(start: t, words: [
                    ("midnight", 270), ("city", 190), ("lights", 170),
                    ("are", 140), ("fading", 300), ("slow", 900)]),
                Self.realLine(start: 0, words: [
                    ("we", 200), ("keep", 260), ("driving", 320),
                    ("through", 200), ("the", 140), ("static", 800)]),
                Self.realLine(start: 0, words: [
                    ("your", 240), ("voice", 280), ("a", 120),
                    ("signal", 300), ("in", 140), ("the", 150),
                    ("noise", 950)]),
                Self.realLine(start: 0, words: [
                    ("hold", 350), ("the", 150), ("line", 1200)]),
                Self.realLine(start: 0, words: [
                    ("midnight", 300), ("city", 220), ("lights", 200),
                    ("are", 160), ("coming", 400), ("home", 1100)]),
            ]
            var out: [LyricLine] = []
            for l in built { out.append(next(l)) }
            return LyricsDocument(lines: out, syncLevel: .syllable)
        }
    }
}
