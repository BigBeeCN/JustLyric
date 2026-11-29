import Foundation

/// Attaches an LRC translation sidecar to a document's lines: exact
/// timestamp match first, else the nearest line start within ±1500 ms —
/// one translation per line. Junk translation lines (empty, `//`, TME /
/// copyright notices, duplicates of the original, credit lines) are dropped
/// before matching.
public enum TranslationMerger {

    public static let nearestToleranceMs = 1500

    public static func attach(lrc: String, to doc: LyricsDocument) -> LyricsDocument {
        let tdoc = LrcParser.parse(lrc)
        var doc = doc
        var attached = 0
        for tl in tdoc.lines {
            let text = tl.text.trimmingCharacters(in: .whitespaces)
            if isJunkTranslation(text) { continue }
            var target = doc.lines.firstIndex { $0.startMs == tl.startMs }
            if target == nil,
               let nearest = doc.lines.indices.min(by: {
                   abs(doc.lines[$0].startMs - tl.startMs)
                       < abs(doc.lines[$1].startMs - tl.startMs) }),
               abs(doc.lines[nearest].startMs - tl.startMs) <= nearestToleranceMs {
                target = nearest
            }
            guard let i = target, doc.lines[i].translation == nil else { continue }
            // A translation equal to the original is not a translation.
            if TextNormalize.title(text) == TextNormalize.title(doc.lines[i].text) {
                continue
            }
            doc.lines[i].translation = text
            attached += 1
        }
        return doc
    }

    private static let tmeRegex = try! NSRegularExpression(
        pattern: "\\bTME\\b")

    /// Empty, `//`, copyright notices, credit-like lines. `TME` is
    /// word-bounded — "APARTMENT" contains the literal substring.
    static func isJunkTranslation(_ text: String) -> Bool {
        if text.isEmpty { return true }
        if text.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            .isEmpty { return true }
        if text.contains("著作权") || text.contains("版权")
            || text.contains("未经许可") || text.contains("未经著作权人")
            || tmeRegex.firstMatch(
                in: text,
                range: NSRange(text.startIndex..., in: text)) != nil {
            return true
        }
        return LyricsCleaner.isCreditLike(text)
    }
}
