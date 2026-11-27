import Foundation

/// Classic LRC parser — faithful port of the semantics documented in
/// `docs/Lyricify 4/Lyrics.md` and `WXRIW/Lyricify-Lyrics-Helper/Parsers/LrcParser.cs`.
///
/// Supported syntax:
/// * header attributes `[ti:…] [ar:…] [al:…] [by:…] [offset:…] [length:…]`
/// * one or more timestamps per line: `[mm:ss.x][mm:ss.xx]text`
/// * timestamps may appear out of order; duplicates for different lines are invalid
///   but multiple timestamps *per* line are valid
/// * blank lines with a timestamp are kept as spacer lines (used for the
///   "呼吸点" breathing-dots effect of the Apple Music Lyrics view)
enum LrcParser {

    /// Parses a complete LRC document (including header attributes).
    static func parse(_ input: String) -> LyricsDocument {
        let parsed = parseInternal(input, collectAttributes: true)
        return LyricsDocument(
            metadata: parsed.metadata,
            lines: parsed.lines,
            format: .lrc,
            syncType: .lineSynced,
            attributes: parsed.attributes,
            appliedOffsetMs: parsed.offset
        )
    }

    /// Parses only the lyric lines (header attributes are ignored).
    static func parseLyrics(_ input: String) -> [LyricLineInfo] {
        parseInternal(input, collectAttributes: false).lines
    }

    // MARK: - Internals

    struct Parsed {
        var metadata = TrackMetadata()
        var lines: [LyricLineInfo] = []
        var attributes: [String: String] = [:]
        var offset = 0
    }

    static func parseInternal(_ input: String, collectAttributes: Bool) -> Parsed {
        var result = Parsed()
        let normalized = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            guard line.hasPrefix("[") else {
                // A plain text line without any timestamp is only kept for unsynced
                // documents; LRC ignores it (matches reference behaviour).
                continue
            }

            // Collect every leading timestamp `[...]`.
            var timestamps: [Int] = []
            var rest = line
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let content = String(rest[rest.index(after: rest.startIndex)..<close])
                if let ts = parseTimestamp(content) {
                    timestamps.append(ts)
                    rest = String(rest[rest.index(after: close)...])
                } else {
                    // Header attribute `[key:value]`.
                    if collectAttributes {
                        let parts = content.split(separator: ":", maxSplits: 1)
                        if parts.count == 2 {
                            let key = String(parts[0]).trimmingCharacters(in: .whitespaces)
                            let value = String(parts[1]).trimmingCharacters(in: .whitespaces)
                            result.attributes[key] = value
                            applyAttribute(key: key, value: value, into: &result)
                        }
                    }
                    // Attributes only occur before the first timestamp of the file,
                    // but keep scanning the remainder of the line defensively.
                    let afterClose = rest[rest.index(after: close)...]
                    if let nextOpen = afterClose.firstIndex(of: "[") {
                        rest = String(rest[nextOpen...])
                    } else {
                        break
                    }
                    continue
                }
            }

            guard !timestamps.isEmpty else { continue }
            let text = rest.trimmingCharacters(in: .whitespaces)

            for ts in timestamps {
                let adjusted = ts - result.offset
                if text.isEmpty {
                    // Spacing / breathing-dot line.
                    result.lines.append(LyricLineInfo(
                        syllables: [SyllableInfo(text: "", start: adjusted, end: adjusted)],
                        isSpacer: true
                    ))
                } else {
                    result.lines.append(LyricLineInfo(text: text, start: adjusted, end: adjusted))
                }
            }
        }

        result.lines.sort { ($0.start, $0.end) < ($1.start, $1.end) }
        deriveEndTimes(&result.lines)
        return result
    }

    private static func applyAttribute(key: String, value: String, into result: inout Parsed) {
        switch key {
        case "ar": result.metadata.artist = value
        case "al": result.metadata.album = value
        case "ti": result.metadata.title = value
        case "length":
            if let ms = parseLength(value) { result.metadata.durationMs = ms }
        case "offset":
            result.offset = Int(value) ?? 0
        default: break
        }
    }

    /// `mm:ss`, `mm:ss.x`, `mm:ss.xx`, `mm:ss.xxx`, `hh:mm:ss.xxx`.
    static func parseTimestamp(_ raw: String) -> Int? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        switch parts.count {
        case 2:
            guard let minutes = Int(parts[0]), let secondsPart = parseSeconds(parts[1]) else { return nil }
            return minutes * 60_000 + secondsPart
        case 3:
            guard let hours = Int(parts[0]), let minutes = Int(parts[1]), let secondsPart = parseSeconds(parts[2]) else { return nil }
            return hours * 3_600_000 + minutes * 60_000 + secondsPart
        default:
            return nil
        }
    }

    /// Parses `ss`, `ss.x`, `ss.xx`, `ss.xxx` into milliseconds.
    private static func parseSeconds(_ raw: Substring) -> Int? {
        let s = String(raw)
        guard let dot = s.firstIndex(of: ".") else {
            guard let sec = Int(s) else { return nil }
            return sec * 1000
        }
        let secPart = String(s[s.startIndex..<dot])
        let fracPart = String(s[s.index(after: dot)...])
        guard let sec = Int(secPart), let frac = Int(fracPart) else { return nil }
        // Scale the fraction to milliseconds: "5" → 500 ms, "50" → 500 ms, "500" → 500 ms.
        let scale = 3 - min(3, fracPart.count)
        return sec * 1000 + frac * Int(pow(10.0, Double(scale)))
    }

    /// `[length:mm:ss]` or plain seconds / milliseconds.
    private static func parseLength(_ value: String) -> Int? {
        if value.contains(":") {
            return parseTimestamp(value)
        }
        if let v = Int(value) {
            return v > 100_000 ? v : v * 1000
        }
        return nil
    }

    /// Derives each line's end time from the next line's start time
    /// (line-synced formats only carry start times).
    static func deriveEndTimes(_ lines: inout [LyricLineInfo]) {
        guard lines.count > 1 else { return }
        for i in 0..<(lines.count - 1) {
            let nextStart = lines[i + 1].start
            if nextStart > lines[i].start {
                lines[i].syllables[lines[i].syllables.count - 1].end = nextStart
            } else if lines[i].duration == 0 {
                lines[i].syllables[lines[i].syllables.count - 1].end = lines[i].start + 3000
            }
        }
        if lines[lines.count - 1].duration == 0 {
            let last = lines.count - 1
            lines[last].syllables[lines[last].syllables.count - 1].end = lines[last].start + 5000
        }
    }
}
