import Foundation
import LyricsKit

public struct CandidateEvaluation: Sendable, Hashable {
    public enum Outcome: Sendable, Hashable {
        case scored(Double)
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
    case pick(index: Int, score: Double, evaluations: [CandidateEvaluation])
    case noMatch(reasons: [String], evaluations: [CandidateEvaluation])
}

/// Scored candidate picker — replaces "first result wins" (the spike showed
/// 6/12 top hits were Live/cover/wrong-version). Hard rejects first, then
/// the ported MatchScorer composite (Lyricify-Lyrics-Helper, Apache-2.0):
/// accept iff score > 15 (tier ≥ prettyHigh).
public enum CandidateSelector {

    /// Acceptance threshold: tier ≥ prettyHigh.
    public static let acceptScore = 15.0

    static let versionWordsLatin = [
        "live", "remix", "inst", "instrumental", "cover", "dj", "karaoke",
        "sped up", "slowed"
    ]
    static let versionWordsCJK = ["伴奏", "降调", "升调", "翻唱", "纯音乐"]

    // MARK: - Normalization (LyricsKit.TextNormalize — shared with TrackRef)

    static func fold(_ s: String) -> String { TextNormalize.fold(s) }

    /// Fully normalized title: fold → strip suffixes → drop punctuation/space.
    public static func normalizeTitle(_ s: String) -> String {
        TextNormalize.title(s)
    }

    /// Split artists on `,` `&` `/` `、` `;` ` feat.` ` ft.` ` x `, normalized set.
    public static func artistSet(_ artists: [String]) -> Set<String> {
        TextNormalize.artistSet(artists)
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
        let qVersion = versionWords(query.title)

        return candidates.map { c in
            // Reject 1: duration mismatch beyond 8 s (both sides known).
            if let qd = query.durationMs, let cd = c.durationMs,
               abs(qd - cd) > 8_000 {
                return CandidateEvaluation(candidate: c, outcome: .rejected(
                    String(format: "duration Δ%.1fs > 8s",
                           Double(abs(qd - cd)) / 1000.0)))
            }
            // Reject 2: version word the query lacks.
            let extra = versionWords(c.title).subtracting(qVersion)
            if let w = extra.sorted().first {
                return CandidateEvaluation(candidate: c, outcome: .rejected(
                    "version word '\(w)' not in query"))
            }
            let score = score(c, for: query)
            if score <= acceptScore {
                return CandidateEvaluation(candidate: c, outcome: .rejected(
                    String(format: "score %.1f < %.0f", score, acceptScore)))
            }
            return CandidateEvaluation(candidate: c, outcome: .scored(score))
        }
    }

    /// Composite MatchScorer score: name + artist + album×0.4 (both known)
    /// + duration. albumArtist is not in our candidate model.
    public static func score(_ c: LyricsSearchCandidate,
                             for query: TrackQuery) -> Double {
        MatchScorer.score(MatchScorer.MatchInput(
            name: CompareName(query.title, c.title),
            artist: CompareArtist(query.artists, c.artists),
            album: (query.album != nil && c.album != nil)
                ? CompareName(query.album!, c.album!) : nil,
            duration: CompareDuration(query.durationMs, c.durationMs)))
    }

    /// Pick the max-scored accepted candidate; ties keep search order.
    public static func select(_ candidates: [LyricsSearchCandidate],
                              for query: TrackQuery) -> SelectionResult {
        let evals = evaluate(candidates, for: query)
        var best: (index: Int, score: Double)?
        for (i, e) in evals.enumerated() {
            guard case .scored(let s) = e.outcome else { continue }
            if best == nil || s > best!.score { best = (i, s) }
        }
        if let best {
            return .pick(index: best.index, score: best.score,
                         evaluations: evals)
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
