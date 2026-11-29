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
