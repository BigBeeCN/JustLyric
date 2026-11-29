import Foundation
import LyricsKit

/// Per-source outcome — every source's fate is visible (HUD/jlctl/eval),
/// never silently missing.
public enum SourceStatus: Sendable, Hashable {
    case chosen
    case available(String)       // reason not chosen
    case noCandidates
    case allRejected(String)     // top reject reason
    case truncated
    case versionMismatch
    case instrumental
    case empty
    case error(String)
    case pending                 // provisional hit: this source hasn't finished
}

public struct SourceReport: Sendable {
    public var source: LyricsSource
    public var status: SourceStatus
    public var candidate: LyricsSearchCandidate?
    public var score: Double?
    public var doc: LyricsDocument?
    public var quality: Quality?
    public var cleaning: CleaningReport?
    /// Median line-start delta vs the agreeing doc set (nil if unpaired).
    public var agreeDeltaMs: Int?
    /// Every candidate this source returned, with its scored/rejected
    /// outcome — feeds the source panel (manual override).
    public var evaluated: [CandidateEvaluation]

    public init(source: LyricsSource, status: SourceStatus,
                candidate: LyricsSearchCandidate? = nil,
                score: Double? = nil, doc: LyricsDocument? = nil,
                quality: Quality? = nil, cleaning: CleaningReport? = nil,
                agreeDeltaMs: Int? = nil,
                evaluated: [CandidateEvaluation] = []) {
        self.source = source
        self.status = status
        self.candidate = candidate
        self.score = score
        self.doc = doc
        self.quality = quality
        self.cleaning = cleaning
        self.agreeDeltaMs = agreeDeltaMs
        self.evaluated = evaluated
    }
}

public struct Backfill: Sendable, Hashable, Codable {
    public var count: Int
    public var from: LyricsSource
    public init(count: Int, from: LyricsSource) {
        self.count = count; self.from = from
    }
}

public struct PipelineHit: Sendable {
    public var doc: LyricsDocument
    public var source: LyricsSource
    public var candidate: LyricsSearchCandidate
    public var score: Double
    public var statuses: [SourceReport]
    public var warnings: [String]
    public var cleaning: CleaningReport?
    public var quality: Quality?
    public var backfill: Backfill?

    public init(doc: LyricsDocument, source: LyricsSource,
                candidate: LyricsSearchCandidate, score: Double,
                statuses: [SourceReport], warnings: [String] = [],
                cleaning: CleaningReport? = nil, quality: Quality? = nil,
                backfill: Backfill? = nil) {
        self.doc = doc; self.source = source; self.candidate = candidate
        self.score = score; self.statuses = statuses
        self.warnings = warnings; self.cleaning = cleaning
        self.quality = quality; self.backfill = backfill
    }
}

public enum PipelineResult: Sendable {
    case hit(PipelineHit)
    case instrumental([SourceReport])
    case noResult(reasons: [String], statuses: [SourceReport])
    case failed([SourceReport])        // only when EVERY source errored
}

/// Multi-source orchestrator (P2b §4): variants per source in order until
/// ≥1 accepted candidate, top-candidate fetch (max 2), then
/// parse → clean → assess; truncated dropped, cross-source version
/// agreement, syncLevel → score tier → source priority choice, translation
/// backfill by normalized-text equality.
public struct LyricsPipeline: Sendable {
    public var providers: [LyricsProvider]
    public var sourceTimeout: Duration

    public init(providers: [LyricsProvider] = LyricsPipeline.liveProviders,
                sourceTimeout: Duration = .seconds(8)) {
        self.providers = providers
        self.sourceTimeout = sourceTimeout
    }

    public static var liveProviders: [LyricsProvider] {
        [QQProvider(), NeteaseProvider(), KugouProvider(), LRCLIBProvider()]
    }

    /// Bumped when the cached-result shape or pipeline semantics change;
    /// LyricsStore rows with another version are misses.
    public static let cacheVersion = 2

    public func fetch(track: TrackRef) async -> PipelineResult {
        await fetch(track: track, onProvisional: nil)
    }

    /// Progressive delivery (P2c): `onProvisional` fires at most once, as
    /// soon as a source yields a trustworthy word-level doc (syncLevel
    /// .syllable, not suspectTruncated, score > 19 ⇒ tier ≥ veryHigh).
    /// Not-yet-finished sources appear as `.pending` in its statuses.
    public func fetch(
        track: TrackRef,
        onProvisional: (@Sendable (PipelineHit) -> Void)?) async -> PipelineResult {
        let built = SearchQueryBuilder.build(track: track)
        return await run(variants: built.variants, track: track,
                         possiblyVideo: built.possiblyVideo,
                         onProvisional: onProvisional)
    }

    /// Direct query (jlctl lyrics/eval) — skips the query builder.
    public func fetch(query: TrackQuery,
                      possiblyVideo: Bool = false) async -> PipelineResult {
        let track = TrackRef(playerBundleID: "", title: query.title,
                             artist: query.artistString, album: query.album,
                             durationMs: query.durationMs)
        return await run(variants: [query], track: track,
                         possiblyVideo: possiblyVideo)
    }

    private func run(
        variants: [TrackQuery], track: TrackRef, possiblyVideo: Bool,
        onProvisional: (@Sendable (PipelineHit) -> Void)? = nil
    ) async -> PipelineResult {
        let timeout = sourceTimeout
        let sources = providers.map(\.source)
            .sorted { $0.priority < $1.priority }
        let reports = await withTaskGroup(of: SourceReport.self) { group in
            for p in providers {
                group.addTask {
                    let report = await raceTimeout(timeout) {
                        await Self.sourceReport(
                            provider: p, variants: variants, track: track)
                    }
                    return report ?? SourceReport(
                        source: p.source, status: .error("timeout"))
                }
            }
            var out: [SourceReport] = []
            var emitted = false
            for await r in group {
                out.append(r)
                if !emitted, let onProvisional,
                   Self.isProvisionalCandidate(r) {
                    emitted = true
                    var partial = out
                    for s in sources where !out.contains(where: {
                        $0.source == s }) {
                        partial.append(SourceReport(
                            source: s, status: .pending))
                    }
                    partial.sort { $0.source.priority < $1.source.priority }
                    if case .hit(let h) = Self.choose(
                        reports: partial, track: track,
                        possiblyVideo: possiblyVideo) {
                        onProvisional(h)
                    }
                }
            }
            return out.sorted { $0.source.priority < $1.source.priority }
        }
        return Self.choose(reports: reports, track: track,
                           possiblyVideo: possiblyVideo)
    }

    /// A report worth showing early: word-level, trustworthy score, full.
    static func isProvisionalCandidate(_ r: SourceReport) -> Bool {
        guard r.doc?.syncLevel == .syllable,
              r.quality?.suspectTruncated != true,
              (r.score ?? 0) > 19 else { return false }
        return true
    }

    /// Race an operation against a timeout — nil means timed out.
    private func raceTimeout<T: Sendable>(
        _ d: Duration,
        _ op: @escaping @Sendable () async -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await op() }
            group.addTask {
                try? await Task.sleep(for: d)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    // MARK: - Per-source search/fetch

    static func sourceReport(provider: LyricsProvider,
                             variants: [TrackQuery],
                             track: TrackRef) async -> SourceReport {
        // Try variants in order until ≥1 accepted candidate (max 3).
        var accepted: [(LyricsSearchCandidate, Double)] = []
        var rejectReason = ""
        var sawAny = false
        var evaluated: [CandidateEvaluation] = []
        for q in variants.prefix(3) {
            let cands: [LyricsSearchCandidate]
            do {
                cands = try await provider.search(q)
            } catch {
                return SourceReport(
                    source: provider.source,
                    status: .error(Self.shortErr(error)))
            }
            if !cands.isEmpty { sawAny = true }
            let evals = CandidateSelector.evaluate(cands, for: q)
            evaluated = evals
            accepted = evals.enumerated().compactMap { (i, e) in
                guard case .scored(let s) = e.outcome else { return nil }
                return (cands[i], s)
            }
            if !accepted.isEmpty { break }
            rejectReason = evals.compactMap { e -> String? in
                guard case .rejected(let r) = e.outcome else { return nil }
                return r
            }.first ?? ""
        }
        guard sawAny else {
            return SourceReport(source: provider.source,
                                status: .noCandidates)
        }
        guard !accepted.isEmpty else {
            return SourceReport(
                source: provider.source,
                status: .allRejected(
                    rejectReason.isEmpty ? "score too low" : rejectReason),
                evaluated: evaluated)
        }

        // Fetch the top accepted candidate; on .empty/failure try the next
        // one — max 2 fetches.
        var lastErr: String?
        for (cand, score) in accepted.prefix(2) {
            let fetched: FetchedLyrics
            do {
                fetched = try await provider.fetch(cand)
            } catch {
                lastErr = Self.shortErr(error)
                continue
            }
            switch fetched {
            case .instrumental:
                return SourceReport(source: provider.source,
                                    status: .instrumental,
                                    candidate: cand, score: score,
                                    evaluated: evaluated)
            case .empty:
                continue
            case .lyrics(let raw):
                let (doc, cleaning) = LyricsCleaner.clean(
                    LyricsParser.parse(raw), track: track)
                guard !doc.lines.isEmpty else { continue }
                let quality = LyricsQuality.assess(
                    doc, trackDurationMs: track.durationMs)
                return SourceReport(source: provider.source,
                                    status: .available(""),
                                    candidate: cand, score: score,
                                    doc: doc, quality: quality,
                                    cleaning: cleaning,
                                    evaluated: evaluated)
            }
        }
        if let lastErr {
            return SourceReport(source: provider.source,
                                status: .error(lastErr),
                                evaluated: evaluated)
        }
        return SourceReport(source: provider.source, status: .empty,
                            evaluated: evaluated)
    }

    static func shortErr(_ e: Error) -> String {
        let s = String(describing: e)
        return s.count > 120 ? String(s.prefix(120)) : s
    }
}
