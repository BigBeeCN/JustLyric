import Foundation

extension LyricsCleaner {

    // MARK: - Singer-label duet detection (P3c-3)

    /// QQ/NetEase mark duet voices with whole lines like
    /// `Dan Reynolds/Aja Volkman：` or `法老:`. A line whose whole text
    /// is `<label><:|：>` (label ≤ 40 chars) is a singer label: it is
    /// removed and assigns `agent` to the following lines until the
    /// next label. First distinct label ⇒ `.primary`, second ⇒
    /// `.secondary`, further labels alternate by first appearance.
    /// "Everyone" labels (`Both`, `All`, `合`, `合唱`, `一起`, or one
    /// containing ≥2 earlier labels joined by `/`, `&`, `和`) ⇒
    /// `.primary`. If the song has fewer than two distinct
    /// non-everyone labels, labels are still removed but `agent`
    /// stays nil (no duet layout). Runs after credit/section removal
    /// so `作词：X` and friends never reach this stage.
    static func extractSingerLabels(_ lines: [LyricLine],
                                    report: inout CleaningReport)
        -> [LyricLine] {
        // Pass 1: collect label lines and the ordered distinct
        // non-everyone labels (normalized for matching).
        var distinct: [String] = []
        var marks: [(idx: Int, everyone: Bool)] = []
        for (i, l) in lines.enumerated() {
            guard let name = singerLabel(l.text) else { continue }
            let everyone = isEveryoneLabel(name, prior: distinct)
            if !everyone, !distinct.contains(normLabel(name)) {
                distinct.append(normLabel(name))
            }
            marks.append((i, everyone))
        }
        guard !marks.isEmpty else { return lines }

        let duet = distinct.count >= 2
        var out: [LyricLine] = []
        var markIdx = 0
        var current: Agent? = nil
        for (i, l) in lines.enumerated() {
            if markIdx < marks.count, marks[markIdx].idx == i {
                report.singerLabels += 1
                report.addExample("singerlabel", l.text)
                if duet {
                    current = marks[markIdx].everyone
                        ? .primary
                        : agent(forLabel: l.text, distinct: distinct)
                }
                markIdx += 1
                continue
            }
            var nl = l
            nl.agent = duet ? current : nil
            out.append(nl)
        }
        return out
    }

    /// `<label><:|：>` whole-line match → the label (≤40 chars).
    static func singerLabel(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let last = t.last, last == ":" || last == "：" else {
            return nil }
        let name = String(t.dropLast())
            .trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name.count <= 40 else { return nil }
        return name
    }

    /// Comparison key: lowercase, strip spaces/separators so
    /// "Dan Reynolds" == "dan reynolds".
    static func normLabel(_ s: String) -> String {
        s.lowercased()
            .components(separatedBy: CharacterSet(
                charactersIn: "  ，,。/.、&·"))
            .joined()
    }

    static let everyoneWords: Set<String> = [
        "both", "all", "合唱", "一起", "合", "大家", "全员",
    ]

    /// True when the label means "all singers": a known group word,
    /// or it embeds ≥2 previously-seen labels (e.g. "Dan/Aja" after
    /// "Dan" and "Aja" were each labelled).
    static func isEveryoneLabel(_ name: String,
                                prior distinct: [String]) -> Bool {
        let n = normLabel(name)
        if everyoneWords.contains(n) { return true }
        return distinct.filter { n.contains($0) }.count >= 2
    }

    /// First-appearance order alternates: 1st → primary, 2nd →
    /// secondary, 3rd → primary, 4th → secondary…
    static func agent(forLabel text: String,
                      distinct: [String]) -> Agent? {
        let name = singerLabel(text).map(normLabel) ?? normLabel(text)
        guard let i = distinct.firstIndex(of: name) else { return nil }
        return i % 2 == 0 ? .primary : .secondary
    }
}
