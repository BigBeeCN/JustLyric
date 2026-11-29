import Foundation
import Testing
import LyricsKit

struct LyricLineTests {
    private func line(_ t: String) -> LyricLine {
        LyricLine(startMs: 0, durationMs: 1000, text: t)
    }

    @Test func backgroundVocalDetection() {
        #expect(line("(echoes in the back)").isBackgroundVocal)
        #expect(line("（和声在回响）").isBackgroundVocal)
        #expect(!line("a (b) c").isBackgroundVocal)      // mid-line parens
        #expect(!line("(unclosed").isBackgroundVocal)
        #expect(!line("()").isBackgroundVocal)           // too short
        #expect(!line("plain line").isBackgroundVocal)
        #expect(line(" (padded) ").isBackgroundVocal)    // trims first
        // Halfwidth open + fullwidth close is NOT a pair.
        #expect(!line("(mixed）").isBackgroundVocal)
    }
}

extension LyricLineTests {
    @Test func subLineAndAgentCodableRoundTrip() throws {
        let sub = SubLine(text: "ooh", syllables: [
            Syllable(text: "ooh", startMs: 100, durationMs: 500)],
            startMs: 100, durationMs: 500, translation: "哦")
        let l = LyricLine(startMs: 0, durationMs: 2000, text: "main",
                          subLine: sub, agent: .secondary)
        let data = try JSONEncoder().encode(l)
        let back = try JSONDecoder().decode(LyricLine.self, from: data)
        #expect(back.subLine == sub)
        #expect(back.agent == .secondary)
    }

    @Test func olderBlobWithoutNewFieldsDecodes() throws {
        // A JSON written before subLine/agent existed must still load.
        let json = #"{"startMs":0,"durationMs":2000,"text":"main","syllables":[]}"#
        let l = try JSONDecoder().decode(
            LyricLine.self, from: Data(json.utf8))
        #expect(l.subLine == nil)
        #expect(l.agent == nil)
    }
}
