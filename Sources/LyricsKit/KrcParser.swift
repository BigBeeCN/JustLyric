import Foundation

/// KRC parser (Kugou word-synced format).
/// `[lineStart,lineDur]<rel,dur,0>text…` — word times are *relative* to the
/// line start. `[language:base64]` carries a JSON payload whose type==1
/// content holds per-line translations. Ported from spikes/lyricsctl.
public enum KrcParser {

    /// Real data uses 3-segment `<rel,dur,0>`; 4-segment variants exist too.
    private static let wordRegex = try! NSRegularExpression(
        pattern: "<(\\d+),(\\d+)(?:,\\d+)*>([^<]*)"
    )

    public static func parse(_ input: String) -> LyricsDocument {
        let normalized = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines: [LyricLine] = []
        for raw in normalized.split(
            separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            // Lyric lines start with a numeric timestamp tag; `[key:…]`
            // attribute headers (id/ti/ar/by/offset/language) are skipped.
            guard line.hasPrefix("["), line.count > 5,
                  line.dropFirst().first?.isNumber == true,
                  let parsed = parseLine(line) else { continue }
            lines.append(parsed)
        }
        if let tag = extractLanguageTag(normalized),
           let translations = Self.translations(from: tag) {
            for i in 0..<min(lines.count, translations.count) {
                let t = translations[i]
                if t != "//" && !t.isEmpty && lines[i].translation == nil {
                    lines[i].translation = t
                }
            }
        }
        return LyricsDocument(lines: lines, syncLevel: .syllable)
    }

    /// `[start,dur…]<rel,dur,0>word…`; nil when no syllables parse.
    static func parseLine(_ line: String) -> LyricLine? {
        guard let close = line.firstIndex(of: "]") else { return nil }
        let header = line[line.index(after: line.startIndex)..<close]
        guard let lineStart = Int(header.split(separator: ",").first ?? "0")
        else { return nil }
        let body = String(line[line.index(after: close)...])
        var syllables: [Syllable] = []
        for m in wordRegex.matches(
            in: body, range: NSRange(body.startIndex..., in: body)) {
            guard let startR = Range(m.range(at: 1), in: body),
                  let durR = Range(m.range(at: 2), in: body),
                  let textR = Range(m.range(at: 3), in: body),
                  let rel = Int(body[startR]), let dur = Int(body[durR])
            else { continue }
            let text = String(body[textR])
            guard !text.isEmpty else { continue }
            syllables.append(Syllable(text: text, startMs: lineStart + rel,
                                      durationMs: dur))
        }
        guard !syllables.isEmpty else { return nil }
        return LyricLine(startMs: lineStart,
                         durationMs: max(0, syllables.last!.endMs - lineStart),
                         text: syllables.map(\.text).joined(),
                         syllables: syllables)
    }

    static func extractLanguageTag(_ krc: String) -> String? {
        guard let open = krc.range(of: "[language:"),
              let close = krc[open.upperBound...].firstIndex(of: "]")
        else { return nil }
        return String(krc[open.upperBound..<close])
    }

    /// Decode the `[language:base64]` JSON payload; type==1 content rows
    /// are per-line translations.
    static func translations(from base64: String) -> [String]? {
        struct Content: Decodable {
            let type: Int?
            let lyricContent: [[String]]?
        }
        struct Payload: Decodable { let content: [Content]? }
        guard let data = Data(base64Encoded: base64),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              let content = payload.content,
              let trans = content.first(where: { $0.type == 1 }),
              let rows = trans.lyricContent else { return nil }
        return rows.map { $0.first ?? "" }
    }
}
