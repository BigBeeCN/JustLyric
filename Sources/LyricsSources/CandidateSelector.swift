import Foundation
import LyricsKit

public struct CandidateEvaluation: Sendable, Hashable {
    public enum Outcome: Sendable, Hashable {
        case scored(Int)
        case rejected(String)
    }
    public var candidate: LyricsSearchCandidate
    public var outcome: Outcome

    public init(candidate: LyricsSearchCandidate, outcome: Outcome) {
        self.candidate = candidate
        self.outcome = outcome
    }
}

public enum SelectionResult: Sendable {
    case pick(index: Int, score: Int, evaluations: [CandidateEvaluation])
    case noMatch(reasons: [String], evaluations: [CandidateEvaluation])
}

/// Scored candidate picker — replaces "first result wins" (the spike showed
/// 6/12 top hits were Live/cover/wrong-version).
public enum CandidateSelector {

    static let versionWordsLatin = [
        "live", "remix", "inst", "instrumental", "cover", "dj", "karaoke",
        "sped up", "slowed"
    ]
    static let versionWordsCJK = ["伴奏", "降调", "升调", "翻唱", "纯音乐"]

    // MARK: - Normalization

    /// lowercase → width-fold → Hant→Hans.
    static func fold(_ s: String) -> String {
        var t = s.lowercased()
        t = t.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? t
        t = t.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? t
        return t
    }

    /// Drop trailing `(…)`, `（…）`, `[…]`, `【…】` and version-ish `- suffix`.
    static func stripSuffixes(_ s: String) -> String {
        var t = s
        let paren = try! NSRegularExpression(
            pattern: "\\s*[\\(\\[（【][^\\)\\]）】]*[\\)\\]）】]\\s*$")
        while let m = paren.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
              let r = Range(m.range, in: t), r.lowerBound > t.startIndex || m.range.length < t.count {
            t = String(t[..<r.lowerBound])
        }
        let dash = try! NSRegularExpression(
            pattern: "\\s*-\\s*.*(remaster|version|edit|mix|live|cover|single|mono|acoustic|demo|deluxe|sped up|slowed).*$",
            options: [.caseInsensitive])
        if let m = dash.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
           let r = Range(m.range, in: t) {
            t = String(t[..<r.lowerBound])
        }
        return t
    }

    /// Fully normalized title: fold → strip suffixes → drop punctuation/space.
    public static func normalizeTitle(_ s: String) -> String {
        fold(stripSuffixes(s))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
    }

    static func normalizeArtist(_ s: String) -> String {
        fold(s).components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }

    /// Split artists on `,` `&` `/` `、` ` feat.` ` ft.` ` x `, normalized set.
    public static func artistSet(_ artists: [String]) -> Set<String> {
        let featSplit = try! NSRegularExpression(
            pattern: "\\s+(?:feat\\.?|ft\\.?|x)\\s+")
        var out = Set<String>()
        for a in artists {
            for part in fold(a).components(separatedBy: .init(charactersIn: ",&/、")) {
                let split = featSplit.stringByReplacingMatches(
                    in: part, range: NSRange(part.startIndex..., in: part),
                    withTemplate: "|")
                for s in split.components(separatedBy: "|") {
                    let n = s.components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
                    if !n.isEmpty { out.insert(n) }
                }
            }
        }
        return out
    }

    /// Version words present in a title (checked before suffix stripping).
    static func versionWords(_ title: String) -> Set<String> {
        let t = fold(title)
        var out = Set<String>()
        for w in versionWordsLatin {
            if t.range(of: "\\b" + NSRegularExpression.escapedPattern(for: w) + "\\b",
                       options: .regularExpression) != nil {
                out.insert(w)
            }
        }
        for w in versionWordsCJK where t.contains(w) { out.insert(w) }
        return out
    }

    // MARK: - Selection

    public static func evaluate(_ candidates: [LyricsSearchCandidate],
                                for query: TrackQuery) -> [CandidateEvaluation] {
        let qTitle = normalizeTitle(query.title)
        let qArtists = artistSet(query.artists)
        let qVersion = versionWords(query.title)

        return candidates.map { c in
            // Reject 1: duration mismatch beyond 8 s (both sides known).
            if let qd = query.durationMs, let cd = c.durationMs,
               abs(qd - cd) > 8_000 {
                return CandidateEvaluation(candidate: c, outcome: .rejected(
                    String(format: "duration Δ%.1fs > 8s", Double(abs(qd - cd)) / 1000.0)))
            }
            // Reject 2: version word the query lacks.
            let extra = versionWords(c.title).subtracting(qVersion)
            if let w = extra.sorted().first {
                return CandidateEvaluation(candidate: c, outcome: .rejected(
                    "version word '\(w)' not in query"))
            }
            var score = 0
            let cTitle = normalizeTitle(c.title)
            if cTitle == qTitle { score += 3 }
            else if !cTitle.isEmpty && !qTitle.isEmpty
                        && (cTitle.contains(qTitle) || qTitle.contains(cTitle)) {
                score += 1
            }
            score += 2 * artistSet(c.artists).intersection(qArtists).count
            if let qa = query.album, let ca = c.album {
                let q = normalizeTitle(qa), a = normalizeTitle(ca)
                if !q.isEmpty && q == a { score += 1 }
            }
            if let qd = query.durationMs, let cd = c.durationMs {
                let d = abs(qd - cd)
                if d <= 2_000 { score += 2 } else if d <= 5_000 { score += 1 }
            }
            return CandidateEvaluation(candidate: c, outcome: .scored(score))
        }
    }

    /// Pick the max-scored candidate; ties keep search order.
    public static func select(_ candidates: [LyricsSearchCandidate],
                              for query: TrackQuery) -> SelectionResult {
        let evals = evaluate(candidates, for: query)
        var best: (index: Int, score: Int)?
        for (i, e) in evals.enumerated() {
            guard case .scored(let s) = e.outcome else { continue }
            if best == nil || s > best!.score { best = (i, s) }
        }
        if let best {
            return .pick(index: best.index, score: best.score, evaluations: evals)
        }
        let reasons = evals.compactMap { e -> String? in
            guard case .rejected(let r) = e.outcome else { return nil }
            return "\(e.candidate.title): \(r)"
        }
        return .noMatch(
            reasons: reasons.isEmpty ? ["no candidates"] : reasons,
            evaluations: evals)
    }
}
