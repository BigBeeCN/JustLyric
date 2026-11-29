import Foundation

/// Format dispatcher: RawLyrics → LyricsDocument. Attaches an LRC
/// translation sidecar when present (providers deliver it separately).
public enum LyricsParser {

    public static func parse(_ raw: RawLyrics) -> LyricsDocument {
        var doc: LyricsDocument
        switch raw.format {
        case .qrc: doc = QrcParser.parse(raw.text)
        case .yrc: doc = YrcParser.parse(raw.text)
        case .krc: doc = KrcParser.parse(raw.text)
        case .lrc: doc = LrcParser.parse(raw.text)
        case .plain: doc = parsePlain(raw.text)
        }
        if let t = raw.translation, !t.isEmpty {
            doc = TranslationMerger.attach(lrc: t, to: doc)
        }
        return doc
    }

    private static func parsePlain(_ text: String) -> LyricsDocument {
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .enumerated()
            .map { LyricLine(startMs: $0.offset, durationMs: 0,
                             text: $0.element) }
        return LyricsDocument(lines: lines, syncLevel: .plain)
    }
}
