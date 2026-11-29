import Foundation

/// What the cleaner did, per rule — counts plus up to 3 example texts each,
/// so HUD/jlctl/eval can show the removals instead of hiding them.
public struct CleaningReport: Sendable, Hashable {
    public var linesBefore = 0
    public var linesAfter = 0
    public var creditLines = 0
    public var titleLines = 0
    public var sectionLines = 0
    public var interleavedLines = 0
    public var latinMerges = 0
    public var fakeGridLines = 0
    public var clippedSyllables = 0
    /// Whole-parenthesized lines folded into the previous line's
    /// subLine (P3c-2).
    public var subLineWhole = 0
    /// Trailing `(…)` segments split off into the line's subLine.
    public var subLineTail = 0
    /// Singer-label lines (`<name><:|：>`) removed for duet detection.
    public var singerLabels = 0
    public var downgradedToLine = false
    public var examples: [String: [String]] = [:]
    /// Full removed/moved line text per rule (credits, title, sections,
    /// interleave, fakegrid) — for `jlctl lyrics --show-removed` audits.
    public var removed: [String: [String]] = [:]

    public init() {}

    mutating func addExample(_ rule: String, _ text: String) {
        var arr = examples[rule] ?? []
        if arr.count < 3 { arr.append(text); examples[rule] = arr }
        removed[rule, default: []].append(text)
    }

    /// One-line summary for the HUD.
    public var summary: String {
        var parts = ["\(linesBefore)→\(linesAfter)L"]
        if creditLines > 0 { parts.append("cred \(creditLines)") }
        if titleLines > 0 { parts.append("title \(titleLines)") }
        if sectionLines > 0 { parts.append("sec \(sectionLines)") }
        if interleavedLines > 0 { parts.append("interleave \(interleavedLines)") }
        if fakeGridLines > 0 { parts.append("fakegrid \(fakeGridLines)") }
        if clippedSyllables > 0 { parts.append("clip \(clippedSyllables)") }
        if subLineWhole + subLineTail > 0 {
            parts.append("subline \(subLineWhole + subLineTail)")
        }
        if singerLabels > 0 { parts.append("singerlabel \(singerLabels)") }
        if latinMerges > 0 { parts.append("merge \(latinMerges)") }
        if downgradedToLine { parts.append("→line-level") }
        return parts.joined(separator: " ")
    }
}

/// Content-based lyric cleanup — position is only a hint (first 20 / last 5
/// for credits, first 3 for the title line); a line is removed because of
/// what it *says*, never because of where it sits.
public enum LyricsCleaner {

    // MARK: - Credit detection

    /// Notice lines are always credit-like. `TME` is NOT a substring marker —
    /// it lives inside apartment/treatment/statement — it matches
    /// case-sensitively with word boundaries below.
    static let noticeMarkers: [String] = [
        "all rights reserved", "used by permission",
        "未经许可", "未经著作权人", "©", "℗",
        "著作权", "版权所有", "享有本翻译作品的著作权",
    ]
    private static let tmeRegex = try! NSRegularExpression(
        pattern: "\\bTME\\b")
    /// Latin `<role> by` credit only at the START of the line — a lyric like
    /// "a story written by you" must stay.
    private static let latinRoleAtStart = try! NSRegularExpression(
        pattern: "^\\s*(lyrics|composed|written|produced|arranged|mixed"
            + "|mastered|recorded|vocals|engineered|published|administered)"
            + " by\\b",
        options: [.caseInsensitive])
    /// `<role-ish prefix> by：…` / `… courtesy of：…` — role word right
    /// before the colon ("Taylor Swift vocals recorded by：…",
    /// "Bon Iver appears courtesy of：Jagjaguwar").
    private static let latinRoleBeforeColon = try! NSRegularExpression(
        pattern: "^[^:：]{1,80}\\b(by|courtesy of)\\s*[:：]",
        options: [.caseInsensitive])
    /// Multi-char CJK role markers — substring match inside a ≤12-char
    /// colon prefix (作词/作曲/编曲/…). Single chars and OP/SP are too common
    /// inside real lyric prefixes — they must BE the whole prefix.
    static let cjkRoleMarkers: [String] = [
        "作词", "作曲", "编曲", "制作人", "制作", "监制", "混音", "母带",
        "和声", "吉他", "贝斯", "鼓手", "贝斯手", "吉他手", "弦乐", "录音",
        "人声", "出品", "发行", "统筹", "企划",
    ]
    /// Whole-prefix markers (prefix lowercased, separators/spaces stripped):
    /// "词：X", "词/曲：X", "OP：X".
    static let cjkWholePrefixMarkers: Set<String> = [
        "词", "曲", "词曲", "鼓", "op", "sp",
    ]

    public static func isCreditLike(_ text: String) -> Bool {
        let folded = text.lowercased()
        if noticeMarkers.contains(where: { folded.contains($0) }) {
            return true
        }
        let range = NSRange(text.startIndex..., in: text)
        if tmeRegex.firstMatch(in: text, range: range) != nil
            || latinRoleAtStart.firstMatch(in: text, range: range) != nil
            || latinRoleBeforeColon.firstMatch(in: text, range: range) != nil {
            return true
        }
        // CJK: only a short role prefix before the FIRST colon counts —
        // "鼓起勇气：再来一次" (lyric) vs "编曲：X" (credit).
        guard let idx = text.firstIndex(where: { $0 == ":" || $0 == "：" })
        else { return false }
        let prefix = text[..<idx].trimmingCharacters(in: .whitespaces)
        guard !prefix.isEmpty, prefix.count <= 12 else { return false }
        let squashed = prefix.lowercased().components(
            separatedBy: CharacterSet(charactersIn: " /、,&·")).joined()
        if cjkWholePrefixMarkers.contains(squashed) { return true }
        return cjkRoleMarkers.contains(where: { prefix.contains($0) })
    }

    // MARK: - clean

    public static func clean(_ doc: LyricsDocument,
                             track: TrackRef?) -> (LyricsDocument, CleaningReport) {
        var report = CleaningReport()
        report.linesBefore = doc.lines.count
        var lines = doc.lines
        var credits = doc.credits

        // 1. Credit lines by content — scan the first 20 + last 5 lines
        //    (exile's block is 11 lines, more than position hints of 10).
        var creditIdx = Set<Int>()
        for i in 0..<min(20, lines.count)
        where isCreditLike(lines[i].text) {
            creditIdx.insert(i)
        }
        for i in max(0, lines.count - 5)..<lines.count
        where isCreditLike(lines[i].text) {
            creditIdx.insert(i)
        }
        if !creditIdx.isEmpty {
            var kept: [LyricLine] = []
            for (i, l) in lines.enumerated() {
                if creditIdx.contains(i) {
                    credits.append(l.text)
                    report.creditLines += 1
                    report.addExample("credits", l.text)
                } else {
                    kept.append(l)
                }
            }
            lines = kept
        }

        // 2. Title line: within the first 3, `<x> - <y>` containing the
        //    normalized track title AND (when known) a track artist.
        if let track {
            var removed = 0
            var kept: [LyricLine] = []
            for (i, l) in lines.enumerated() {
                if i - removed < 3,
                   isTitleLine(l.text, track: track) {
                    credits.append(l.text)
                    removed += 1
                    report.titleLines += 1
                    report.addExample("title", l.text)
                } else {
                    kept.append(l)
                }
            }
            lines = kept
        }

        // 3. Section markers — dropped, not credited.
        lines = lines.filter { l in
            if isSectionMarker(l.text) {
                report.sectionLines += 1
                report.addExample("sections", l.text)
                return false
            }
            return true
        }

        // 4. Interleaved CJK translation lines (krc→qrc tools embed them in
        //    the body — Self Aware has 50).
        lines = extractInterleaved(lines, report: &report)

        // 5–7. Per-line syllable stages: Latin merge → fake-grid drop →
        //      clipHolds.
        var syllableLines = 0
        var gridDropped = 0
        for i in lines.indices where !lines[i].syllables.isEmpty {
            let merged = SyllableStages.mergeLatinWords(lines[i].syllables)
            report.latinMerges += lines[i].syllables.count - merged.count
            let noSpace = merged.filter {
                !$0.text.trimmingCharacters(in: .whitespaces).isEmpty
            }
            if SyllableStages.looksEvenlySplit(noSpace) {
                lines[i].syllables = []
                gridDropped += 1
                report.addExample("fakegrid", lines[i].text)
                continue
            }
            let clipped = SyllableStages.clipHolds(merged)
            report.clippedSyllables += zip(merged, clipped)
                .filter { $0.durationMs != $1.durationMs }.count
            lines[i].syllables = clipped
            syllableLines += 1
        }
        report.fakeGridLines = gridDropped
        if gridDropped > 0,
           Double(gridDropped) / Double(syllableLines + gridDropped) > 0.5 {
            for i in lines.indices { lines[i].syllables = [] }
            report.downgradedToLine = true
        }

        // 7.5. Background-vocal sub-lines (P3c-2): a whole-parenthesized
        //      line overlapping the previous line folds into its
        //      `subLine`; a trailing `(…)` segment splits off the line's
        //      tail. Mid-line parentheses stay untouched.
        lines = extractSubLines(lines, report: &report)

        // 7.6. Singer labels (P3c-3): whole-line `<name><:|：>` markers
        //      are removed; when ≥2 distinct non-"everyone" labels
        //      appear, following lines get `agent` (duet layout).
        lines = extractSingerLabels(lines, report: &report)

        // 8. Sync level may only degrade.
        var syncLevel = doc.syncLevel
        if !lines.contains(where: { !$0.syllables.isEmpty }) {
            syncLevel = lines.contains { $0.startMs > 0 || $0.durationMs > 0 }
                ? .line : .plain
        }
        report.linesAfter = lines.count
        return (LyricsDocument(lines: lines, syncLevel: syncLevel,
                               credits: credits), report)
    }

    // MARK: - helpers

    /// `<x> - <y>` whose normalized text contains the normalized title and,
    /// when the track's artist is known, at least one normalized artist.
    static func isTitleLine(_ text: String, track: TrackRef) -> Bool {
        let t = TextNormalize.title(track.title)
        guard !t.isEmpty else { return false }
        let parts = text.components(
            separatedBy: CharacterSet(charactersIn: "-–—"))
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard parts.count >= 2 else { return false }
        let norm = TextNormalize.title(text)
        guard norm.contains(t) else { return false }
        let artists = TextNormalize.artistSet([track.artist])
        return artists.isEmpty || artists.contains { norm.contains($0) }
    }

    private static let sectionRegex = try! NSRegularExpression(
        pattern: "^\\[?\\s*(verse|chorus|pre-chorus|post-chorus|bridge|intro|outro|hook|refrain|interlude|breakdown)(\\s*\\d+)?\\s*\\]?$",
        options: [.caseInsensitive])

    static func isSectionMarker(_ text: String) -> Bool {
        let squashed = text.replacingOccurrences(of: " ", with: "")
        return sectionRegex.firstMatch(
            in: squashed,
            range: NSRange(squashed.startIndex..., in: squashed)) != nil
    }

    static func hasLatinLetters(_ s: String) -> Bool {
        s.range(of: "[A-Za-z]", options: .regularExpression) != nil
    }

    /// CJK text with no run of ≥3 Latin letters (a name may appear, a
    /// translation must not read like an English line).
    static func isCJKOnly(_ s: String) -> Bool {
        SyllableStages.containsCJK(s)
            && s.range(of: "[A-Za-z]{3,}", options: .regularExpression) == nil
    }

    /// ≥60 % of non-CJK-only lines contain Latin letters AND ≥5 *squeezed*
    /// CJK-only lines directly follow Latin lines ⇒ those CJK lines are
    /// embedded translations (krc→qrc tools like Self Aware's — a bilingual
    /// song has too few pairs). "Squeezed" = the line is short and strictly
    /// shorter than the line it follows: the converter crams each
    /// translation into a sliver of the gap (Self Aware: ≤1.1 s vs 1.9–3.7 s
    /// lyric lines), while a real lyric line after a Latin hook is
    /// full-length (≥1.5 s, usually longer than the hook — 哪里都是你,
    /// 花太阳彩虹你, IF YOU). Once the pattern is detected, *all* CJK-only
    /// lines after Latin lines are extracted (a few translations get long
    /// slots and aren't squeezed). Each is removed from the body; it
    /// becomes the preceding line's translation only when that slot is
    /// still empty (an LRC sidecar wins).
    static func extractInterleaved(_ lines: [LyricLine],
                                   report: inout CleaningReport) -> [LyricLine] {
        guard !lines.isEmpty else { return lines }
        let nonCJK = lines.filter { !isCJKOnly($0.text) }
        guard !nonCJK.isEmpty else { return lines }
        let latinCount = nonCJK.filter { hasLatinLetters($0.text) }.count
        guard Double(latinCount) / Double(nonCJK.count) >= 0.6
        else { return lines }
        func isSqueezed(_ i: Int) -> Bool {
            lines[i].durationMs <= 1200
                && lines[i].durationMs < lines[i - 1].durationMs
        }
        // Detection counts only squeezed pairs — the presence of the interleave
        // pattern. Once detected, every CJK-only line after a Latin line is
        // extracted: the same file occasionally gives a translation a long slot
        // (Self Aware), so squeezing can't be the extraction condition too.
        var squeezed = 0
        for i in 1..<lines.count
        where hasLatinLetters(lines[i - 1].text) && isCJKOnly(lines[i].text)
                && isSqueezed(i) {
            squeezed += 1
        }
        guard squeezed >= 5 else { return lines }
        var pairs: [(Int, Int)] = []
        for i in 1..<lines.count
        where hasLatinLetters(lines[i - 1].text) && isCJKOnly(lines[i].text) {
            pairs.append((i - 1, i))
        }
        var out = lines
        for (lat, cjk) in pairs.reversed() {
            report.interleavedLines += 1
            report.addExample("interleave", out[cjk].text)
            if out[lat].translation == nil {
                out[lat].translation = out[cjk].text
            }
            out.remove(at: cjk)
        }
        return out
    }
}
