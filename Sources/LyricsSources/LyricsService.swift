import Foundation
import LyricsKit

public struct LyricsFetchReport: Sendable {
    public var result: LyricsFetchResult
    public var evaluations: [CandidateEvaluation]
    public var elapsedMs: Int
    public var cleaning: CleaningReport?
    public var quality: Quality?

    public init(result: LyricsFetchResult,
                evaluations: [CandidateEvaluation], elapsedMs: Int,
                cleaning: CleaningReport? = nil,
                quality: Quality? = nil) {
        self.result = result
        self.evaluations = evaluations
        self.elapsedMs = elapsedMs
        self.cleaning = cleaning
        self.quality = quality
    }
}

/// QQ-only pipeline for P2a: search → score → fetch → parse → clean → assess.
/// Every failure path is explicit — no silent stale content.
public struct LyricsService: Sendable {
    public init(provider: QQProvider = QQProvider()) { self.provider = provider }
    private let provider: QQProvider

    public func fetch(_ query: TrackQuery) async -> LyricsFetchReport {
        let t0 = Date()
        func done(_ r: LyricsFetchResult,
                  _ e: [CandidateEvaluation] = [],
                  cleaning: CleaningReport? = nil,
                  quality: Quality? = nil) -> LyricsFetchReport {
            LyricsFetchReport(result: r, evaluations: e,
                              elapsedMs: Int(Date().timeIntervalSince(t0) * 1000),
                              cleaning: cleaning, quality: quality)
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
                let (lyric, translation) = try await provider.fetchLyricText(
                    id: candidate.extra["id"] ?? candidate.id,
                    mid: candidate.extra["mid"] ?? candidate.id)
                guard let lyric, !lyric.isEmpty else {
                    return done(.noResult(["QQ: no lyric content for top candidate"]), evals)
                }
                let raw = RawLyrics(
                    format: QrcParser.looksSynced(lyric) ? .qrc : .lrc,
                    text: lyric, translation: translation)
                let track = TrackRef(playerBundleID: "", title: query.title,
                                     artist: query.artistString,
                                     durationMs: query.durationMs)
                let (doc, cleaning) = LyricsCleaner.clean(
                    LyricsParser.parse(raw), track: track)
                let quality = LyricsQuality.assess(
                    doc, trackDurationMs: query.durationMs)
                guard !doc.lines.isEmpty else {
                    return done(.noResult(["QQ: lyric parsed to 0 lines"]),
                                evals, cleaning: cleaning, quality: quality)
                }
                return done(.hit(doc, candidate, score: score), evals,
                            cleaning: cleaning, quality: quality)
            } catch {
                return done(.failed(error), evals)
            }
        }
    }
}
