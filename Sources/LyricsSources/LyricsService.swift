import Foundation
import LyricsKit

public struct LyricsFetchReport: Sendable {
    public var result: PipelineResult
    public var elapsedMs: Int

    public init(result: PipelineResult, elapsedMs: Int) {
        self.result = result
        self.elapsedMs = elapsedMs
    }
}

/// Multi-source lyrics fetch facade (P2b): delegates to LyricsPipeline —
/// QQ + NetEase + Kugou + LRCLIB in parallel, per-source statuses visible.
/// Every failure path is explicit — no silent stale content.
public struct LyricsService: Sendable {
    public init(pipeline: LyricsPipeline = LyricsPipeline()) {
        self.pipeline = pipeline
    }
    private let pipeline: LyricsPipeline

    /// Direct query path (jlctl lyrics / eval): skips the query builder.
    public func fetch(_ query: TrackQuery,
                      possiblyVideo: Bool = false) async -> LyricsFetchReport {
        let t0 = Date()
        let result = await pipeline.fetch(
            query: query, possiblyVideo: possiblyVideo)
        return LyricsFetchReport(
            result: result,
            elapsedMs: Int(Date().timeIntervalSince(t0) * 1000))
    }

    /// Track path (app): video-title cleanup + query variants applied.
    public func fetch(
        track: TrackRef,
        onProvisional: (@Sendable (PipelineHit) -> Void)? = nil
    ) async -> LyricsFetchReport {
        let t0 = Date()
        let result = await pipeline.fetch(
            track: track, onProvisional: onProvisional)
        return LyricsFetchReport(
            result: result,
            elapsedMs: Int(Date().timeIntervalSince(t0) * 1000))
    }
}
