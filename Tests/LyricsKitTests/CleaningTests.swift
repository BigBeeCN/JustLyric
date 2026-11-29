import Testing
import Foundation
@testable import LyricsKit

/// Synthetic fixtures only — never real lyric text. Structures are modeled
/// on the provider dumps (YRC tuples + JSON credits, KRC relative tuples +
/// language payload, QRC trailing tuples, krc→qrc interleave).
private func line(_ start: Int, _ dur: Int = 4000, _ text: String,
                  syls: [Syllable] = []) -> LyricLine {
    LyricLine(startMs: start, durationMs: dur, text: text, syllables: syls)
}

private func syl(_ text: String, _ start: Int, _ dur: Int = 200) -> Syllable {
    Syllable(text: text, startMs: start, durationMs: dur)
}

private func doc(_ lines: [LyricLine],
                 level: SyncLevel = .syllable) -> LyricsDocument {
    LyricsDocument(lines: lines, syncLevel: level)
}

// MARK: - Parsers

struct YrcParserTests {
    @Test func tuplesAndJsonCredits() {
        let yrc = """
        {"t":0,"c":[{"tx":"作词: "},{"tx":"Fake Name"}]}
        {"t":1000,"c":[{"tx":"作曲: "},{"tx":"Fake Name"}]}
        [6610,1200](6610,210,0)Line (6820,420,0)one (7240,570,0)alpha
        [8800,1000](8800,300,0)第二 (9100,400,0)行乙
        """
        let doc = LyricsParser.parse(
            RawLyrics(format: .yrc, text: yrc))
        #expect(doc.credits == ["作词: Fake Name", "作曲: Fake Name"])
        #expect(doc.lines.count == 2)
        #expect(doc.lines[0].text == "Line one alpha")
        #expect(doc.lines[0].syllables.count == 3)
        #expect(doc.lines[0].syllables[0].startMs == 6610)
        #expect(doc.lines[1].text == "第二 行乙")
    }
}

struct KrcParserTests {
    @Test func relativeTuplesAndLanguagePayload() {
        // [language:] base64 of {"content":[{"type":1,"lyricContent":[["译文一"],["译文二"]]}]}
        let payload = Data("""
        {"content":[{"type":1,"lyricContent":[["译文一"],["译文二"]]}]}
        """.utf8).base64EncodedString()
        let krc = """
        [id:$00000000]
        [ti:Fake Song]
        [language:\(payload)]
        [0,2000]<0,200,0>第<200,200,0>一<400,200,0>行<600,200,0>甲
        [3000,1000]<0,250,0>Line<250,250,0> <500,250,0>two<750,250,0>
        """
        let doc = LyricsParser.parse(
            RawLyrics(format: .krc, text: krc))
        #expect(doc.lines.count == 2)
        // KRC word times are relative to the line start.
        #expect(doc.lines[0].syllables[3].startMs == 600)
        #expect(doc.lines[1].syllables[2].startMs == 3500)
        #expect(doc.lines[0].translation == "译文一")
        #expect(doc.lines[1].translation == "译文二")
    }
}

struct QrcCreditQuotesTests {
    @Test func unescapedQuotesInCreditLine() {
        let qrc = """
        [ti:Fake]
        [0,500]Some(0,100) "quoted"(100,200) credit(300,200) by：(500,0)X
        [5000,2000]Real(5000,500) lyric(5500,500) line(6000,500)
        """
        let doc = QrcParser.parse(qrc)
        #expect(doc.lines.count == 2)
        #expect(doc.lines[0].text.contains("\""))
    }
}

// MARK: - TranslationMerger

struct TranslationMergerTests {
    private func lyrics() -> LyricsDocument {
        doc([line(10_000, 4000, "Line one alpha"),
             line(20_000, 4000, "Line two beta"),
             line(30_000, 4000, "Line three gamma")])
    }

    @Test func exactTimestampAttach() {
        let lrc = "[00:10.00]甲一\n[00:30.00]丙三"
        let out = TranslationMerger.attach(lrc: lrc, to: lyrics())
        #expect(out.lines[0].translation == "甲一")
        #expect(out.lines[1].translation == nil)
        #expect(out.lines[2].translation == "丙三")
    }

    @Test func nearestWithin1500() {
        // 900 ms off the 20 s line ⇒ attaches; 2400 ms off ⇒ dropped.
        let lrc = "[00:20.90]乙二\n[00:32.40]太远"
        let out = TranslationMerger.attach(lrc: lrc, to: lyrics())
        #expect(out.lines[1].translation == "乙二")
        #expect(out.lines[2].translation == nil)
    }

    @Test func junkDropped() {
        let lrc = """
        [00:10.00]//
        [00:20.00]TME享有本翻译作品的著作权
        [00:30.00]Line three gamma
        """
        let out = TranslationMerger.attach(lrc: lrc, to: lyrics())
        #expect(out.lines.allSatisfy { $0.translation == nil })
    }
}

// MARK: - LyricsCleaner

struct LyricsCleanerTests {

    private func track(_ title: String) -> TrackRef {
        TrackRef(playerBundleID: "x", title: title, artist: "a")
    }

    @Test func elevenLineCreditBlock() {
        // Modeled on exile's QRC head: title + 11 credit-ish lines.
        let credits = [
            line(0, 460, "Fake Song -Fake Artist/Second"),
            line(500, 500, "Written by：Someone One/Two"),
            line(1000, 500, "© 2020 FAKE Publishing, administered by：X"),
            line(1500, 500, "Publishing, administered by：Songs Of Y"),
            line(2000, 500, "Publishing, administered by：House Z"),
            line(2500, 300, "All Rights Reserved. Used by Permission."),
            line(3000, 500, "Produced by：Producer A"),
            line(3500, 500, "Recorded by：Recorder B"),
            line(4000, 500, "Recorded by：Recorder B and C at Studio"),
            line(4500, 500, "Mixed by：Mixer D"),
            line(5000, 500, "Mastered by：Master E"),
        ]
        let body = [line(10_000, 4000, "Line one alpha"),
                    line(20_000, 4000, "Line two beta")]
        let (out, rep) = LyricsCleaner.clean(
            doc(credits + body), track: track("Fake Song"))
        #expect(out.lines.count == 2)
        #expect(rep.creditLines == 10)          // 11 minus the title line
        #expect(rep.titleLines == 1)
        #expect(out.credits.count == 11)
        #expect(out.lines[0].text == "Line one alpha")
    }

    @Test func sectionMarkersDropped() {
        let (out, rep) = LyricsCleaner.clean(
            doc([line(0, 60, "[Verse 1]"),
                 line(1000, 4000, "Line one alpha"),
                 line(5000, 60, "Pre-Chorus"),
                 line(6000, 4000, "Line two beta"),
                 line(9000, 60, "[chorus]")]),
            track: nil)
        #expect(out.lines.count == 2)
        #expect(rep.sectionLines == 3)
    }

    @Test func interleavedTranslationsExtracted() {
        // 8 Latin + 5 CJK ⇒ 62 % Latin, 5 pairs — the Self Aware shape.
        var lines: [LyricLine] = []
        for i in 0..<5 {
            lines.append(line(i * 10000, 4000, "Latin line \(i) alpha"))
            lines.append(line(i * 10000 + 5000, 500, "译文第\(i)行"))
        }
        lines.append(line(50_000, 3000, "Latin line five"))
        lines.append(line(55_000, 3000, "Latin line six"))
        lines.append(line(60_000, 3000, "Latin line seven"))
        let (out, rep) = LyricsCleaner.clean(doc(lines), track: nil)
        #expect(rep.interleavedLines == 5)
        #expect(out.lines.count == 8)
        #expect(out.lines[0].translation == "译文第0行")
        #expect(out.lines[4].translation == "译文第4行")
        #expect(out.lines[5].translation == nil)
    }

    @Test func realLyricsAfterLatinHooksUntouched() {
        // 哪里都是你 / IF YOU shape: full-length lyric lines following short
        // Latin hooks — not squeezed, so nothing is moved even with ≥5 pairs.
        var lines: [LyricLine] = []
        for i in 0..<6 {
            lines.append(line(i * 10000, 1600, "Short hook \(i)"))
            lines.append(line(i * 10000 + 2000, 2500, "译文第\(i)行长句"))
        }
        let (out, rep) = LyricsCleaner.clean(doc(lines), track: nil)
        #expect(rep.interleavedLines == 0)
        #expect(out.lines.count == 12)
    }

    @Test func bilingualChineseSongUntouched() {
        // Mostly CJK + 2 English lines ⇒ below the 60 % guard, nothing moves.
        let lines = [
            line(0, 3000, "第一行甲"), line(5000, 3000, "第二行乙"),
            line(10_000, 3000, "第三行丙"), line(15_000, 3000, "An English hook"),
            line(20_000, 3000, "第四行丁"), line(25_000, 3000, "第五行戊"),
            line(30_000, 3000, "Another English bit"),
            line(35_000, 3000, "第六行己"), line(40_000, 3000, "第七行庚"),
        ]
        let (out, rep) = LyricsCleaner.clean(doc(lines), track: nil)
        #expect(rep.interleavedLines == 0)
        #expect(out.lines.count == 9)
        #expect(out.lines.allSatisfy { $0.translation == nil })
    }

    @Test func latinMergeKeepsText() {
        let syls = [syl("He", 1000), syl("llo", 1200),
                    syl(" ", 1400, 0), syl("wor", 1400), syl("ld", 1600)]
        var l = line(1000, 1000, "Hello world", syls: syls)
        let merged = SyllableStages.mergeLatinWords(syls)
        #expect(merged.map(\.text).joined() == "Hello world")
        l.syllables = merged
        #expect(l.text == l.syllables.map(\.text).joined())
        #expect(merged.count == 3)     // "Hello" " " "world"
    }

    @Test func fakeGridDroppedButNaturalKept() {
        // Evenly split ≥6 syllables, CV ~0 ⇒ fake grid.
        let grid = (0..<8).map { syl("w\($0) ", 1000 + $0 * 200, 200) }
        // Natural: steps 150/600/90/400/700/120 ⇒ CV high.
        let nat = [syl("a ", 1000, 150), syl("b ", 1150, 300),
                   syl("c ", 1750, 90), syl("d ", 1840, 200),
                   syl("e ", 2240, 400), syl("f ", 2940, 120)]
        let (out, rep) = LyricsCleaner.clean(
            doc([line(1000, 2000, "grid line alpha", syls: grid),
                 line(5000, 2000, "natural line beta", syls: nat)]),
            track: nil)
        #expect(rep.fakeGridLines == 1)
        #expect(out.lines[0].syllables.isEmpty)
        #expect(!out.lines[1].syllables.isEmpty)
    }

    @Test func majorityFakeGridDowngradesDoc() {
        let grid = (0..<8).map { syl("w\($0) ", 1000 + $0 * 200, 200) }
        let lines = [
            line(1000, 1000, "g1", syls: grid),
            line(3000, 1000, "g2", syls: grid),
            line(5000, 1000, "nat", syls: [syl("a ", 5000, 100),
                                           syl("b ", 5300, 400)]),
        ]
        let (out, rep) = LyricsCleaner.clean(doc(lines), track: nil)
        #expect(rep.downgradedToLine)
        #expect(out.syncLevel == .line)
        #expect(out.lines.allSatisfy { $0.syllables.isEmpty })
    }

    @Test func clipHoldsCapsTails() {
        // median step 200 ⇒ cap 200; the 2000 ms tail is cut.
        let syls = [syl("a ", 1000, 200), syl("b ", 1200, 200),
                    syl("c ", 1400, 2000)]
        let clipped = SyllableStages.clipHolds(syls)
        #expect(clipped[2].durationMs == 200)
        #expect(clipped[0].durationMs == 200)
    }

    @Test func cjkLineWithNameIsNotCJKOnly() {
        // A name run ≥3 letters keeps the line out of interleave detection.
        #expect(!LyricsCleaner.isCJKOnly("向着 Sia 的歌"))
        #expect(LyricsCleaner.isCJKOnly("第二行乙"))
    }

    @Test func creditDetection() {
        // Notices always credit-like.
        #expect(LyricsCleaner.isCreditLike("© 2020 Fake Label"))
        #expect(LyricsCleaner.isCreditLike("TME享有本翻译作品的著作权"))
        #expect(LyricsCleaner.isCreditLike("All Rights Reserved"))
        // TME must be a bounded word — not inside ordinary words.
        #expect(!LyricsCleaner.isCreditLike(
            "I signed the lease on the apartment"))
        #expect(!LyricsCleaner.isCreditLike("TREATMENT OF A STATEMENT"))
        // Latin roles only at line start or right before a colon.
        #expect(LyricsCleaner.isCreditLike("Lyrics by：Fake Name"))
        #expect(LyricsCleaner.isCreditLike("Written by Fake Name"))
        #expect(LyricsCleaner.isCreditLike(
            "Bon Iver appears courtesy of：Jagjaguwar"))
        #expect(LyricsCleaner.isCreditLike(
            "Fake Artist vocals recorded by：Fake Eng"))
        #expect(!LyricsCleaner.isCreditLike("a story written by you"))
        #expect(!LyricsCleaner.isCreditLike("the tale was composed by fate"))
        // CJK roles: only a short colon prefix counts; single-char/OP/SP
        // markers must be the whole prefix.
        #expect(LyricsCleaner.isCreditLike("词：张三"))
        #expect(LyricsCleaner.isCreditLike("作曲：李四"))
        #expect(LyricsCleaner.isCreditLike("OP：Universal Music"))
        #expect(LyricsCleaner.isCreditLike("词/曲：王五"))
        #expect(LyricsCleaner.isCreditLike("鼓：赵六"))
        #expect(LyricsCleaner.isCreditLike("鼓手：钱七"))
        #expect(!LyricsCleaner.isCreditLike("鼓起勇气：再来一次"))
        #expect(!LyricsCleaner.isCreditLike("心中的曲：还在响"))
        #expect(!LyricsCleaner.isCreditLike("歌词里的秘密：都藏在这里面"))
        #expect(!LyricsCleaner.isCreditLike("we made it: together"))
    }

    @Test func titleLineNeedsArtist() {
        let tr = TrackRef(playerBundleID: "x", title: "Fake Song",
                          artist: "Jane Doe")
        let (out, rep) = LyricsCleaner.clean(
            doc([line(0, 500, "Fake Song - Jane Doe/Fake Artist"),
                 line(1000, 500, "Fake Song - Somebody Else"),
                 line(10_000, 4000, "Line one alpha")]),
            track: tr)
        #expect(rep.titleLines == 1)
        #expect(out.lines.count == 2)
        #expect(out.lines[0].text == "Fake Song - Somebody Else")
    }

    @Test func rapLikeTimingKept() {
        // CV ≈ 0.095 — rap/human timing, NOT a machine grid (<0.03).
        var at = 1000
        var rap: [Syllable] = []
        for (i, step) in [180, 220, 190, 210, 170, 200].enumerated() {
            rap.append(syl("w\(i) ", at, step)); at += step
        }
        // Exact grid — CV ~0.
        let grid = (0..<6).map {
            syl("g\($0) ", 1000 + $0 * 198, 198)
        }
        let (out, rep) = LyricsCleaner.clean(
            doc([line(1000, 1500, "rap line alpha", syls: rap),
                 line(5000, 1500, "grid line beta", syls: grid)]),
            track: nil)
        #expect(rep.fakeGridLines == 1)
        #expect(!out.lines[0].syllables.isEmpty)
        #expect(out.lines[1].syllables.isEmpty)
    }
}

// MARK: - Quality

struct LyricsQualityTests {
    @Test func truncatedFlags() {
        // 2 lines ending at 10 s of a 361 s track ⇒ truncated (After Hours).
        let doc = LyricsDocument(
            lines: [line(0, 5000, "Line one alpha"),
                    line(5000, 5000, "Line two beta")],
            syncLevel: .line)
        let q = LyricsQuality.assess(doc, trackDurationMs: 361_000)
        #expect(q.suspectTruncated)
        #expect(q.lineCount == 2)

        let full = LyricsDocument(
            lines: (0..<30).map { line($0 * 10_000, 5000, "l\($0)") },
            syncLevel: .line)
        let q2 = LyricsQuality.assess(full, trackDurationMs: 361_000)
        #expect(!q2.suspectTruncated)
        #expect(abs((q2.coverage ?? 0) - 0.83) < 0.05)
    }
}

// MARK: - Background-vocal sub-lines (P3c-2)

struct SubLineExtractionTests {

    /// (a) A whole-parenthesized line starting ≤300 ms after the
    /// previous line's end folds into its subLine.
    @Test func parenthesizedLineFoldsIntoPrevious() {
        let (out, rep) = LyricsCleaner.clean(
            doc([line(1000, 3000, "main vocal one"),
                 line(3900, 1500, "(ooh in the back)"),
                 line(6000, 2000, "next main line")]),
            track: nil)
        #expect(rep.subLineWhole == 1)
        #expect(out.lines.count == 2)
        let sub = out.lines[0].subLine
        #expect(sub?.text == "ooh in the back")
        #expect(sub?.startMs == 3900)
        #expect(sub?.durationMs == 1500)
    }

    /// Parentheses are stripped from syllable texts too.
    @Test func subLineSyllablesStripped() {
        let (out, _) = LyricsCleaner.clean(
            doc([line(1000, 3000, "main vocal one"),
                 line(3500, 1500, "(echo echo)",
                      syls: [syl("(echo", 3500, 600), syl(" ", 4100, 0),
                             syl("echo)", 4100, 900)])]),
            track: nil)
        let sub = out.lines[0].subLine
        #expect(sub?.text == "echo echo")
        #expect(sub?.syllables.map(\.text) == ["echo", " ", "echo"])
    }

    /// (a) Negative: a parenthesized line far from the previous line's
    /// end stays standalone.
    @Test func parenthesizedLineTooFarStaysStandalone() {
        let (out, rep) = LyricsCleaner.clean(
            doc([line(1000, 2000, "main vocal one"),
                 line(9000, 1500, "(distant echo)")]),
            track: nil)
        #expect(rep.subLineWhole + rep.subLineTail == 0)
        #expect(out.lines.count == 2)
        #expect(out.lines[0].subLine == nil)
        #expect(out.lines[1].isBackgroundVocal)
    }

    /// (b) A trailing parenthetical segment at a syllable boundary
    /// splits into the line's subLine.
    @Test func trailingParenSplitsIntoSubLine() {
        let syls = [syl("sing", 1000, 400), syl(" ", 1400, 0),
                    syl("along", 1400, 600), syl(" ", 2000, 0),
                    syl("(ooh", 2000, 500), syl(" ", 2500, 0),
                    syl("ahh)", 2500, 800)]
        let (out, rep) = LyricsCleaner.clean(
            doc([line(1000, 2300, "sing along (ooh ahh)", syls: syls)]),
            track: nil)
        #expect(rep.subLineTail == 1)
        #expect(out.lines.count == 1)
        let l = out.lines[0]
        #expect(l.text == "sing along")
        #expect(l.syllables.map(\.text) == ["sing", " ", "along", " "])
        let sub = l.subLine
        #expect(sub?.text == "ooh ahh")
        #expect(sub?.syllables.map(\.text) == ["ooh", " ", "ahh"])
        #expect(sub?.startMs == 2000)
    }

    /// (b) Negative: mid-line parentheses are untouched.
    @Test func midLineParenUntouched() {
        let (out, rep) = LyricsCleaner.clean(
            doc([line(1000, 2000, "he (yeah) said go"),
                 line(6000, 2000, "plain line")]),
            track: nil)
        #expect(rep.subLineWhole + rep.subLineTail == 0)
        #expect(out.lines[0].text == "he (yeah) said go")
        #expect(out.lines[0].subLine == nil)
    }

    /// (b) Negative: a line that is ONLY a parenthesis handled by (a)
    /// or stays — (b) never leaves an empty main part.
    @Test func parenOnlyLineDoesNotSplit() {
        let (out, rep) = LyricsCleaner.clean(
            doc([line(9000, 1500, "(only echo)")]),
            track: nil)
        #expect(rep.subLineWhole + rep.subLineTail == 0)
        #expect(out.lines.count == 1)
        #expect(out.lines[0].subLine == nil)
    }

    /// (b) Negative: a paren not on a syllable boundary is unsafe to
    /// split (would invent timing inside a sung unit).
    @Test func midSyllableParenUntouched() {
        let syls = [syl("singing(along)", 1000, 1200)]
        let (out, rep) = LyricsCleaner.clean(
            doc([line(1000, 1200, "singing(along)", syls: syls)]),
            track: nil)
        #expect(rep.subLineWhole + rep.subLineTail == 0)
        #expect(out.lines[0].subLine == nil)
    }

    /// Two parenthesized lines after one main: first folds, second
    /// stays standalone (one subLine slot per line).
    @Test func secondParenLineStaysStandalone() {
        let (out, rep) = LyricsCleaner.clean(
            doc([line(1000, 3000, "main vocal one"),
                 line(3800, 1000, "(first echo)"),
                 line(3900, 1000, "(second echo)")]),
            track: nil)
        #expect(rep.subLineWhole == 1)
        #expect(out.lines.count == 2)
        #expect(out.lines[0].subLine?.text == "first echo")
        #expect(out.lines[1].isBackgroundVocal)
    }
}

// MARK: - Singer-label duet detection (P3c-3)

struct SingerLabelTests {
    /// Two distinct labels: first → primary, second → secondary; an
    /// "everyone" label (Both) routes back to primary.
    @Test func labelsAssignAgents() {
        let (out, rep) = LyricsCleaner.clean(
            doc([line(1000, 1000, "Dan Reynolds："),
                 line(2000, 2000, "did all my dreams"),
                 line(4000, 2000, "never mean one thing"),
                 line(6000, 1000, "Aja Volkman："),
                 line(7000, 2000, "does happiness lie"),
                 line(9000, 1000, "Both："),
                 line(10000, 2000, "we cry together")]),
            track: nil)
        #expect(rep.singerLabels == 3)
        #expect(out.lines.count == 4)
        #expect(out.lines[0].text == "did all my dreams")
        #expect(out.lines[0].agent == .primary)
        #expect(out.lines[1].agent == .primary)
        #expect(out.lines[2].agent == .secondary)
        #expect(out.lines[3].agent == .primary)   // Both ⇒ everyone
    }

    /// A combined label containing ≥2 earlier labels = everyone.
    @Test func combinedLabelIsEveryone() {
        let (out, _) = LyricsCleaner.clean(
            doc([line(1000, 1000, "Dan："),
                 line(2000, 1000, "verse one"),
                 line(3000, 1000, "Aja："),
                 line(4000, 1000, "verse two"),
                 line(5000, 1000, "Dan/Aja："),
                 line(6000, 1000, "together now")]),
            track: nil)
        #expect(out.lines[0].agent == .primary)
        #expect(out.lines[1].agent == .secondary)
        #expect(out.lines[2].agent == .primary)
    }

    /// Only one distinct non-everyone label: labels still removed,
    /// agents stay nil (no duet layout).
    @Test func singleLabelNoDuet() {
        let (out, rep) = LyricsCleaner.clean(
            doc([line(1000, 1000, "Lil skil："),
                 line(2000, 1000, "first verse here"),
                 line(3000, 1000, "second verse here")]),
            track: nil)
        #expect(rep.singerLabels == 1)
        #expect(out.lines.count == 2)
        #expect(out.lines[0].agent == nil)
        #expect(out.lines[1].agent == nil)
    }

    /// Third and fourth distinct labels alternate by first appearance.
    @Test func thirdLabelAlternates() {
        let (out, _) = LyricsCleaner.clean(
            doc([line(0, 500, "A："), line(500, 500, "line a"),
                 line(1000, 500, "B："), line(1500, 500, "line b"),
                 line(2000, 500, "C："), line(2500, 500, "line c"),
                 line(3000, 500, "D："), line(3500, 500, "line d")]),
            track: nil)
        #expect(out.lines[0].agent == .primary)
        #expect(out.lines[1].agent == .secondary)
        #expect(out.lines[2].agent == .primary)
        #expect(out.lines[3].agent == .secondary)
    }

    /// Negatives: label >40 chars is a lyric; text after the colon is
    /// a lyric; a line without a colon is a lyric.
    @Test func negatives() {
        let long = String(repeating: "x", count: 41)
        let (out, rep) = LyricsCleaner.clean(
            doc([line(0, 500, "\(long)："),
                 line(500, 500, "鼓起勇气：再来一次"),
                 line(1000, 500, "plain lyric line")]),
            track: nil)
        #expect(rep.singerLabels == 0)
        #expect(out.lines.count == 3)
        #expect(out.lines.allSatisfy { $0.agent == nil })
    }

    /// Credit lines ending in a colon are already gone before this
    /// stage — they must not count as singer labels.
    @Test func creditColonLineNotLabel() {
        let (out, rep) = LyricsCleaner.clean(
            doc([line(0, 500, "作词：Fake Name"),
                 line(500, 500, "real first line"),
                 line(1500, 500, "another line")]),
            track: nil)
        #expect(rep.singerLabels == 0)
        #expect(rep.creditLines == 1)
        #expect(out.lines[0].agent == nil)
    }
}
