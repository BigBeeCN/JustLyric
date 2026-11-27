import Foundation
import LyricsKit

public struct LyricsFetchReport: Sendable {
    public var result: LyricsFetchResult
    public var evaluations: [CandidateEvaluation]
    public var elapsedMs: Int

    public init(result: LyricsFetchResult,
                evaluations: [CandidateEvaluation], elapsedMs: Int) {
        self.result = result
        self.evaluations = evaluations
        self.elapsedMs = elapsedMs
    }
}

/// QQ-only pipeline for P1: search → score → fetch → parse.
/// Every failure path is explicit — no silent stale content.
public struct LyricsService: Sendable {
    public init(provider: QQProvider = QQProvider()) { self.provider = provider }
    private let provider: QQProvider

    public func fetch(_ query: TrackQuery) async -> LyricsFetchReport {
        let t0 = Date()
        func done(_ r: LyricsFetchResult,
                  _ e: [CandidateEvaluation] = []) -> LyricsFetchReport {
            LyricsFetchReport(result: r, evaluations: e,
                              elapsedMs: Int(Date().timeIntervalSince(t0) * 1000))
        }

        let candidates: [LyricsSearchCandidate]
        do {
            candidates = try await provider.search(query)
        } catch {
            return done(.failed(error))
        }
        guard !candidates.isEmpty else {
            return done(.noResult(["QQ: search returned 0 candidates"]))
        }

        switch CandidateSelector.select(candidates, for: query) {
        case .noMatch(let reasons, let evals):
            return done(.noResult(reasons), evals)
        case .pick(let index, let score, let evals):
            let candidate = candidates[index]
            do {
                let (lyric, _) = try await provider.fetchLyricText(
                    id: candidate.extra["id"] ?? candidate.id,
                    mid: candidate.extra["mid"] ?? candidate.id)
                guard let lyric, !lyric.isEmpty else {
                    return done(.noResult(["QQ: no lyric content for top candidate"]), evals)
                }
                let doc = QrcParser.looksSynced(lyric)
                    ? QrcParser.parse(lyric)
                    : LrcParser.parse(lyric)
                guard !doc.lines.isEmpty else {
                    return done(.noResult(["QQ: lyric parsed to 0 lines"]), evals)
                }
                return done(.hit(doc, candidate, score: score), evals)
            } catch {
                return done(.failed(error), evals)
            }
        }
    }
}
