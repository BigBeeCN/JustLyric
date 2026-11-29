import Foundation

/// YRC parser (NetEase word-synced format).
/// `[start,dur](s,d,0)word(s,d,0)word…` — absolute tuples precede their text.
/// `{"t":…,"c":[{"tx":…}]}` JSON lines are credits — they go to `credits`,
/// never to body lines. Ported from spikes/lyricsctl (Test/2 origin).
public enum YrcParser {

    private static let wordRegex = try! NSRegularExpression(
        pattern: "\\((\\d+),(\\d+),\\d+\\)([^()]*)"
    )
    private static let tagRegex = try! NSRegularExpression(
        pattern: "^\\[(\\d+),(\\d+)\\]"
    )

    public static func parse(_ input: String) -> LyricsDocument {
        var lines: [LyricLine] = []
        var credits: [String] = []
        let normalized = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        for raw in normalized.split(
            separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("{") {
                if let credit = parseCreditLine(line) {
                    credits.append(credit)
                }
                continue
            }
            if let l = parseLine(line) { lines.append(l) }
        }
        return LyricsDocument(lines: lines, syncLevel: .syllable,
                              credits: credits)
    }

    /// `{"t":N,"c":[{"tx":…},…]}` → joined tx text; nil on any other shape.
    static func parseCreditLine(_ line: String) -> String? {
        struct Credit: Decodable { let tx: String? }
        struct Row: Decodable { let t: Int?; let c: [Credit]? }
        guard let data = line.data(using: .utf8),
              let row = try? JSONDecoder().decode(Row.self, from: data),
              let cells = row.c else { return nil }
        let text = cells.compactMap(\.tx).joined()
            .trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    /// `[start,dur]` tag + `(s,d,0)` tuples; nil when no syllables parse.
    static func parseLine(_ raw: String) -> LyricLine? {
        var line = raw
        var tagStart: Int?
        var tagDur: Int?
        if let m = tagRegex.firstMatch(
               in: line, range: NSRange(line.startIndex..., in: line)),
           let r = Range(m.range, in: line) {
            tagStart = Int(line[Range(m.range(at: 1), in: line)!])
            tagDur = Int(line[Range(m.range(at: 2), in: line)!])
            line = String(line[r.upperBound...])
        }
        var syllables: [Syllable] = []
        for m in wordRegex.matches(
            in: line, range: NSRange(line.startIndex..., in: line)) {
            guard let startR = Range(m.range(at: 1), in: line),
                  let durR = Range(m.range(at: 2), in: line),
                  let textR = Range(m.range(at: 3), in: line),
                  let start = Int(line[startR]),
                  let dur = Int(line[durR]) else { continue }
            let text = String(line[textR])
            guard !text.isEmpty else { continue }
            syllables.append(Syllable(text: text, startMs: start,
                                      durationMs: dur))
        }
        guard !syllables.isEmpty else { return nil }
        let text = syllables.map(\.text).joined()
        let start = tagStart ?? syllables[0].startMs
        let end = tagDur.map { start + $0 } ?? syllables.last!.endMs
        return LyricLine(startMs: start, durationMs: max(0, end - start),
                         text: text, syllables: syllables)
    }
}
