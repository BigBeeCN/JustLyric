import Testing
@testable import LyricsKit

struct LineLocatorTests {
    let lines = [
        LyricLine(startMs: 1000, durationMs: 2000, text: "a"),
        LyricLine(startMs: 4000, durationMs: 2000, text: "b"),
        LyricLine(startMs: 9000, durationMs: 1000, text: "c"),
    ]

    @Test func edges() {
        #expect(LineLocator.index(at: 0, in: lines) == nil)
        #expect(LineLocator.index(at: 999, in: lines) == nil)
        #expect(LineLocator.index(at: 1000, in: lines) == 0)
        #expect(LineLocator.index(at: 3999, in: lines) == 0)
        #expect(LineLocator.index(at: 4000, in: lines) == 1)
        #expect(LineLocator.index(at: 99999, in: lines) == 2)
        #expect(LineLocator.index(at: 5, in: []) == nil)
    }
}

struct QrcParserTests {
    @Test func parsesSyllables() {
        let qrc = """
        [ti:t][ar:a]
        [offset:0]
        [1000,2000]Hello (1000,500)wor(1500,600)ld(2100,400)
        [5000,1000]第(5000,250)二(5250,250)行(5500,500)
        """
        let doc = QrcParser.parse(qrc)
        #expect(doc.syncLevel == .syllable)
        #expect(doc.lines.count == 2)
        #expect(doc.lines[0].text == "Hello world")
        #expect(doc.lines[0].startMs == 1000)
        #expect(doc.lines[0].syllables[1].startMs == 1500)
        #expect(doc.lines[0].syllables[1].durationMs == 600)
        #expect(doc.lines[1].startMs == 5000)
    }

    @Test func offsetShiftsTimestamps() {
        let doc = QrcParser.parse("[offset:500]\n[1000,500]a(1000,500)\n")
        #expect(doc.lines[0].startMs == 500)
        #expect(doc.lines[0].syllables[0].startMs == 500)
    }

    @Test func detectsSync() {
        #expect(QrcParser.looksSynced("word(100,200)") == true)
        #expect(QrcParser.looksSynced("[00:01.00]plain") == false)
    }
}

struct LrcParserTests {
    @Test func parsesTimestamps() {
        let lrc = """
        [ti:x]
        [00:01.00]first
        [00:05.50][00:20.00]second
        [00:10.00]
        """
        let doc = LrcParser.parse(lrc)
        #expect(doc.syncLevel == .line)
        #expect(doc.lines.count == 4)
        #expect(doc.lines[0].startMs == 1000)
        #expect(doc.lines[0].text == "first")
        #expect(doc.lines[1].startMs == 5500)
        #expect(doc.lines[1].durationMs == 4500)
        #expect(doc.lines[2].startMs == 10000)
        #expect(doc.lines[2].text == "")
        #expect(doc.lines[3].startMs == 20000)
    }

    @Test func unsyncedBecomesPlain() {
        let doc = LrcParser.parse("just\nsome\ntext\n")
        #expect(doc.syncLevel == .plain)
        #expect(doc.lines.count == 3)
    }
}
