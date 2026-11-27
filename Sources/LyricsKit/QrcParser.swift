import Foundation

/// QRC parser (QQ Music word-synced format).
/// `[start,dur]Word (s,d)word(s,d)…` — the `(start,duration)` tuple belongs to
/// the text *before* it. Ported from spikes/lyricsctl (Test/2 origin).
public enum QrcParser {

    private static let wordRegex = try! NSRegularExpression(
        pattern: "(.*?)\\((\\d+),(\\d+)\\)"
    )
    private static let tagRegex = try! NSRegularExpression(
        pattern: "^\\[(\\d+),(\\d+)\\]"
    )

    /// Split `[key:value]` attribute headers off; returns (offsetMs, body).
    static func splitHeader(_ input: String) -> (Int, String) {
        var offset = 0
        var bodyLines: [String] = []
        let normalized = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        for raw in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.hasPrefix("["), let close = line.firstIndex(of: "]") {
                let content = String(line[line.index(after: line.startIndex)..<close])
                if let colon = content.firstIndex(of: ":"),
                   content[content.startIndex..<colon].allSatisfy({ !$0.isNumber }) {
                    let key = String(content[content.startIndex..<colon])
                        .trimmingCharacters(in: .whitespaces)
                    let value = String(content[content.index(after: colon)...])
                        .trimmingCharacters(in: .whitespaces)
                    if key == "offset" { offset = Int(value) ?? 0 }
                    let rest = line[line.index(after: close)...]
                        .trimmingCharacters(in: .whitespaces)
                    if rest.isEmpty { continue }
                }
            }
            bodyLines.append(line)
        }
        return (offset, bodyLines.joined(separator: "\n"))
    }

    /// True when the text carries QRC `(start,dur)` syllable tuples.
    public static func looksSynced(_ input: String) -> Bool {
        input.range(of: #"\(\d+,\d+\)"#, options: .regularExpression) != nil
    }

    public static func parse(_ input: String) -> LyricsDocument {
        let (offset, body) = splitHeader(input)
        var lines: [LyricLine] = []
        for raw in body.split(separator: "\n", omittingEmptySubsequences: false) {
            if let line = parseLine(String(raw)) { lines.append(line) }
        }
        if offset != 0 {
            for i in lines.indices {
                lines[i].startMs -= offset
                for j in lines[i].syllables.indices {
                    lines[i].syllables[j].startMs -= offset
                }
            }
        }
        return LyricsDocument(lines: lines, syncLevel: .syllable)
    }

    /// `[start,dur]` tag + `(s,d)` tuples; nil when no syllables parse.
    static func parseLine(_ raw: String) -> LyricLine? {
        var line = raw
        var tagStart: Int?
        var tagDur: Int?
        let fullRange = NSRange(line.startIndex..., in: line)
        if let m = tagRegex.firstMatch(in: line, range: fullRange),
           let r = Range(m.range, in: line) {
            tagStart = Int(line[Range(m.range(at: 1), in: line)!])
            tagDur = Int(line[Range(m.range(at: 2), in: line)!])
            line = String(line[r.upperBound...])
        }
        var syllables: [Syllable] = []
        for m in wordRegex.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
            guard let textR = Range(m.range(at: 1), in: line),
                  let startR = Range(m.range(at: 2), in: line),
                  let durR = Range(m.range(at: 3), in: line),
                  let start = Int(line[startR]), let dur = Int(line[durR]) else { continue }
            syllables.append(Syllable(text: String(line[textR]),
                                      startMs: start, durationMs: dur))
        }
        guard !syllables.isEmpty else { return nil }
        let text = syllables.map(\.text).joined()
        let start = tagStart ?? syllables[0].startMs
        let end = tagDur.map { start + $0 } ?? syllables.last!.endMs
        return LyricLine(startMs: start, durationMs: max(0, end - start),
                         text: text, syllables: syllables)
    }
}
