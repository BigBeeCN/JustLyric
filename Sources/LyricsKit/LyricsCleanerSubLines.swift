extension LyricsCleaner {

    // MARK: - Background-vocal sub-lines (P3c-2)

    /// (a) A whole-parenthesized line starting ≤300 ms after the
    /// previous main line's end becomes that line's `subLine`
    /// (parentheses stripped; only when the slot is free). Otherwise it
    /// stays a standalone bg-vocal line. (b) A trailing `(…)` segment at
    /// a line's tail splits into `subLine` when the paren lands exactly
    /// on a syllable boundary and the main part stays non-empty.
    static func extractSubLines(_ lines: [LyricLine],
                                report: inout CleaningReport) -> [LyricLine] {
        var out: [LyricLine] = []
        for line in lines {
            if line.isBackgroundVocal,
               let prev = out.last,
               line.startMs <= prev.endMs + 300,
               prev.subLine == nil {
                out[out.count - 1].subLine = SubLine(
                    text: stripParens(line.text),
                    syllables: stripParensSyllables(line.syllables),
                    startMs: line.startMs, durationMs: line.durationMs,
                    translation: line.translation)
                report.subLineWhole += 1
                report.addExample("subline", line.text)
                continue
            }
            if let (main, sub) = splitTrailingParen(line) {
                var m = main
                m.subLine = sub
                out.append(m)
                report.subLineTail += 1
                report.addExample("subline", sub.text)
            } else {
                out.append(line)
            }
        }
        return out
    }

    /// Strip one wrapping pair of parens from text.
    static func stripParens(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard t.count > 2,
              (t.hasPrefix("(") && t.hasSuffix(")"))
                || (t.hasPrefix("（") && t.hasSuffix("）"))
        else { return t }
        return String(t.dropFirst().dropLast())
            .trimmingCharacters(in: .whitespaces)
    }

    /// Strip paren characters living in the first/last syllable texts.
    static func stripParensSyllables(_ syls: [Syllable]) -> [Syllable] {
        var s = syls
        if let first = s.firstIndex(where: {
            !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }) {
            s[first].text = s[first].text.replacingOccurrences(
                of: "(", with: "").replacingOccurrences(of: "（", with: "")
        }
        if let last = s.lastIndex(where: {
            !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }) {
            s[last].text = s[last].text.replacingOccurrences(
                of: ")", with: "").replacingOccurrences(of: "）", with: "")
        }
        return s
    }

    /// Split a line `main…(tail)` — returns (main, subLine) only when
    /// the last char is a close paren, the matching open paren is the
    /// last one in the text, it lands exactly on a syllable boundary,
    /// and both the main part and the tail stay non-empty.
    static func splitTrailingParen(_ line: LyricLine)
        -> (LyricLine, SubLine)? {
        let t = line.text
        guard let close = t.last, close == ")" || close == "）",
              let openIdx = t.lastIndex(where: { $0 == "(" || $0 == "（" })
        else { return nil }
        let inner = String(
            t[t.index(after: openIdx)..<t.index(before: t.endIndex)])
            .trimmingCharacters(in: .whitespaces)
        let mainText = String(t[..<openIdx])
            .trimmingCharacters(in: .whitespaces)
        guard !inner.isEmpty, !mainText.isEmpty else { return nil }

        // The paren must land exactly on a syllable boundary (else the
        // tail would split a sung unit's timing).
        let parenOffset = t.distance(from: t.startIndex, to: openIdx)
        var splitIdx: Int?, accum = 0
        for (i, s) in line.syllables.enumerated() {
            if accum == parenOffset { splitIdx = i; break }
            accum += s.text.count
        }
        if splitIdx == nil, accum == parenOffset {
            splitIdx = line.syllables.count
        }
        guard let k = splitIdx else { return nil }

        var main = line
        var subSyls: [Syllable] = []
        if k < line.syllables.count {
            subSyls = Array(line.syllables[k...])
            main.syllables = Array(line.syllables[..<k])
        } else if !line.syllables.isEmpty {
            return nil      // paren past the syllable text — unsafe
        }
        subSyls = stripParensSyllables(subSyls)
        main.text = mainText
        main.durationMs = main.syllables.isEmpty
            ? line.durationMs
            : max(0, (main.syllables.last?.endMs ?? line.startMs)
                - line.startMs)
        let subStart = subSyls.first?.startMs
            ?? line.startMs + main.durationMs
        let sub = SubLine(text: inner, syllables: subSyls,
                          startMs: subStart,
                          durationMs: max(0, line.endMs - subStart))
        return (main, sub)
    }
}
