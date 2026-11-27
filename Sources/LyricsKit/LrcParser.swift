import Foundation

/// Classic LRC parser. Header attributes `[ti:] [ar:] [offset:]`; multiple
/// timestamps per line allowed; timestamped blank lines kept as spacers.
/// Ported from spikes/lyricsctl (Test/2 origin).
public enum LrcParser {

    private static let tsRegex = try! NSRegularExpression(
        pattern: "^(\\d+):(\\d+(?:\\.\\d+)?)$"
    )

    public static func parse(_ input: String) -> LyricsDocument {
        var offset = 0
        var lines: [LyricLine] = []
        var plain: [String] = []
        let normalized = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        for raw in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            guard line.hasPrefix("[") else {
                if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                    plain.append(line)
                }
                continue
            }
            var timestamps: [Int] = []
            var rest = line
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let content = String(rest[rest.index(after: rest.startIndex)..<close])
                if let ts = parseTimestamp(content) {
                    timestamps.append(ts)
                    rest = String(rest[rest.index(after: close)...])
                } else {
                    if content.hasPrefix("offset:"),
                       let v = Int(content.dropFirst("offset:".count)
                            .trimmingCharacters(in: .whitespaces)) {
                        offset = v
                    }
                    let after = rest[rest.index(after: close)...]
                    if let next = after.firstIndex(of: "[") {
                        rest = String(after[next...])
                    } else {
                        rest = ""
                    }
                }
            }
            guard !timestamps.isEmpty else { continue }
            let text = rest.trimmingCharacters(in: .whitespaces)
            for ts in timestamps {
                lines.append(LyricLine(startMs: ts, durationMs: 0, text: text))
            }
        }

        if lines.isEmpty && !plain.isEmpty {
            return LyricsDocument(
                lines: plain.enumerated().map {
                    LyricLine(startMs: $0.offset, durationMs: 0, text: $0.element)
                },
                syncLevel: .plain
            )
        }
        lines.sort { $0.startMs < $1.startMs }
        // Line duration = gap to the next line (last line gets 5 s).
        for i in lines.indices {
            let next = i + 1 < lines.count ? lines[i + 1].startMs : lines[i].startMs + 5000
            lines[i].durationMs = max(0, next - lines[i].startMs)
        }
        if offset != 0 {
            for i in lines.indices { lines[i].startMs -= offset }
        }
        return LyricsDocument(lines: lines, syncLevel: .line)
    }

    static func parseTimestamp(_ content: String) -> Int? {
        let range = NSRange(content.startIndex..., in: content)
        guard let m = tsRegex.firstMatch(in: content, range: range),
              m.range.location == 0,
              let minR = Range(m.range(at: 1), in: content),
              let secR = Range(m.range(at: 2), in: content),
              let minutes = Int(content[minR]),
              let seconds = Double(content[secR]) else { return nil }
        return minutes * 60_000 + Int((seconds * 1000).rounded())
    }
}
