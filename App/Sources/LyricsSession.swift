import Foundation
import LyricsKit
import LyricsSources
import LyricsStore
import NowPlaying

/// Lyrics for the current track (P2c): manual override → persistent cache
/// → multi-source pipeline with progressive (provisional) delivery.
/// Per-song timing offsets persist via `track_offsets`.
/// Driven by NowPlayingService.onTrackChange; a generation token drops
/// late results from the previous track.
@MainActor @Observable
final class LyricsSession {
    enum State {
        case idle
        case loading
        case loaded(LyricsDocument)
        case instrumental
        case noResult([String])
        case failed(String)
    }

    private(set) var state: State = .idle
    private(set) var fetchMs: Int?
    private(set) var chosen: LyricsSearchCandidate?
    private(set) var chosenSource: LyricsSource?
    private(set) var chosenScore: Double?
    private(set) var statuses: [SourceReport] = []
    private(set) var warnings: [String] = []
    private(set) var backfill: Backfill?
    private(set) var cleaning: CleaningReport?
    private(set) var quality: Quality?
    /// Showing an early word-level hit while other sources finish.
    private(set) var isProvisional = false
    /// Displayed row came from the local cache — "缓存" badge.
    private(set) var isCacheHit = false
    /// User-picked candidate is in effect — "手动" badge.
    private(set) var isManual = false
    /// Persistent per-song lyric timing offset (ms) — applied where the
    /// old session-only diagnostic offset was applied.
    private(set) var trackOffsetMs = 0

    /// Set by the App: mirror of the offset onto NowPlayingService.
    var service: NowPlayingService?
    /// nil ⇒ persistence disabled (DB failed to open).
    let store: LyricsStore?
    /// Provider lookup for override picks (live by default).
    var providers: [LyricsProvider]

    private var fetchTask: Task<Void, Never>?
    private var generation = 0
    private var resolveStart = Date()

    /// stderr trail for jlctl-free verification runs (timing evidence).
    private func log(_ msg: String) {
        let ms = Int(Date().timeIntervalSince(resolveStart) * 1000)
        FileHandle.standardError.write(
            "[session +\(ms)ms] \(msg)\n".data(using: .utf8)!)
    }
    private let lyricService: LyricsService
    private var songKey = ""
    private var track: TrackRef?

    init(store: LyricsStore? = nil,
         providers: [LyricsProvider] = LyricsPipeline.liveProviders) {
        self.store = store ?? (try? LyricsStore())
        self.providers = providers
        self.lyricService = LyricsService()
    }

    /// Per-source one-line status for the HUD / "未找到" listing.
    var sourceStatusText: [String] {
        statuses.map { r in
            let s: String
            switch r.status {
            case .chosen: s = "chosen \(r.doc?.syncLevel.rawValue ?? "")"
            case .available(let w): s = "available (\(w.isEmpty ? "not chosen" : w))"
            case .noCandidates: s = "no candidates"
            case .allRejected(let w): s = "all rejected: \(w)"
            case .truncated: s = "truncated"
            case .versionMismatch: s = "version mismatch"
            case .instrumental: s = "instrumental"
            case .empty: s = "empty"
            case .pending: s = "pending"
            case .error(let e): s = "error: \(e)"
            }
            return "\(r.source.displayName)：\(s)"
        }
    }

    /// All evaluated candidates per source for the source popover.
    var sourceCandidates: [(SourceReport, CandidateEvaluation)] {
        statuses.flatMap { r in r.evaluated.map { (r, $0) } }
    }

    // MARK: - Track change

    func trackChanged(_ track: TrackRef?, serviceGeneration: Int) {
        generation = serviceGeneration
        fetchTask?.cancel()
        fetchMs = nil
        chosen = nil; chosenSource = nil; chosenScore = nil
        statuses = []; warnings = []
        backfill = nil; cleaning = nil; quality = nil
        isProvisional = false; isCacheHit = false; isManual = false
        self.track = track
        songKey = track.map(SongKey.key(track:)) ?? ""

        guard let track, !track.title.isEmpty else {
            state = .idle
            return
        }
        state = .loading
        let gen = generation
        fetchTask = Task { await self.resolve(track: track, gen: gen) }
    }

    private func resolve(track: TrackRef, gen: Int) async {
        resolveStart = Date()
        log("resolve '\(track.title)' key=\(songKey)")
        // 0. Restore the persistent per-song offset.
        let off = (await store?.offset(for: songKey)) ?? 0
        trackOffsetMs = off
        service?.trackOffsetMs = Double(off)

        // 1. Manual override wins.
        if let ov = await store?.override(for: songKey) {
            log("manual override → \(ov.source.rawValue)")
            isManual = true
            await fetchCandidate(ov.candidate, source: ov.source,
                                 track: track, gen: gen, cacheResult: true)
            return
        }

        // 2. Fresh cache row — instant, no network.
        if let entry = await store?.cached(
            songKey: songKey, durationMs: track.durationMs) {
            log("cache hit kind=\(entry.kind.rawValue)")
            isCacheHit = true
            switch entry.kind {
            case .hit where entry.doc != nil:
                // Show the cached choice in the popover even though
                // snapshot statuses carry no candidate objects — and
                // synthesize the row entirely if none were stored.
                var st = entry.statuses
                if let src = entry.source {
                    if let i = st.firstIndex(where: { $0.source == src }) {
                        st[i].candidate = st[i].candidate ?? entry.candidate
                    } else {
                        st.append(SourceReport(
                            source: src, status: .chosen,
                            candidate: entry.candidate))
                    }
                }
                apply(doc: entry.doc!, candidate: entry.candidate,
                      source: entry.source, score: nil,
                      statuses: st, warnings: entry.warnings,
                      gen: gen)
            case .instrumental:
                guard live(gen) else { return }
                statuses = entry.statuses
                state = .instrumental
            case .noResult:
                guard live(gen) else { return }
                statuses = entry.statuses
                state = .noResult(entry.reasons)
            default:
                break
            }
            if case .loaded = state { return }
            if case .loading = state {} else { return }
        }

        // 3. Full pipeline with progressive delivery.
        await runPipeline(track: track, gen: gen)
    }

    private func runPipeline(track: TrackRef, gen: Int) async {
        let report = await lyricService.fetch(track: track) { hit in
            Task { @MainActor in
                guard self.live(gen) else { return }
                self.isProvisional = true
                self.log("provisional \(hit.source.rawValue) "
                         + "\(hit.doc.syncLevel.rawValue)")
                self.apply(hit: hit, gen: gen)
            }
        }
        guard live(gen) else { return }
        isProvisional = false
        fetchMs = report.elapsedMs
        if case .hit(let h) = report.result {
            log("final \(h.source.rawValue) in \(report.elapsedMs)ms")
        } else {
            log("final \(report.result.kindName) in \(report.elapsedMs)ms")
        }
        apply(result: report.result, gen: gen)
        // Cache the final result only.
        await store?.store(songKey: songKey,
                           durationMs: track.durationMs,
                           result: report.result)
    }

    /// Fetch one explicit candidate (override pick / popover click).
    /// Persists the override when `persist` is true.
    private func fetchCandidate(_ cand: LyricsSearchCandidate,
                                source: LyricsSource, track: TrackRef,
                                gen: Int, cacheResult: Bool,
                                persist: Bool = false) async {
        guard let provider = providers.first(where: {
            $0.source == source }) else {
            guard live(gen) else { return }
            state = .failed("no provider for \(source.displayName)")
            return
        }
        let t0 = Date()
        do {
            let fetched = try await provider.fetch(cand)
            guard live(gen) else { return }
            fetchMs = Int(Date().timeIntervalSince(t0) * 1000)
            log("picked \(source.rawValue)/\(cand.id) in \(fetchMs!)ms")
            switch fetched {
            case .lyrics(let raw):
                let (doc, cleaning) = LyricsCleaner.clean(
                    LyricsParser.parse(raw), track: track)
                let quality = LyricsQuality.assess(
                    doc, trackDurationMs: track.durationMs)
                self.cleaning = cleaning
                self.quality = quality
                // The picked source shows as chosen so the popover and
                // HUD can display it even without a fresh pipeline run.
                var st = statuses
                if let i = st.firstIndex(where: { $0.source == source }) {
                    st[i].status = .chosen
                    st[i].candidate = cand
                    st[i].doc = doc
                } else {
                    st.insert(SourceReport(
                        source: source, status: .chosen,
                        candidate: cand, doc: doc), at: 0)
                }
                apply(doc: doc, candidate: cand, source: source,
                      score: nil, statuses: st, warnings: [],
                      gen: gen)
                if persist {
                    await store?.setOverride(
                        songKey: songKey, source: source, candidate: cand)
                }
                if cacheResult || persist {
                    await store?.store(
                        songKey: songKey, durationMs: track.durationMs,
                        result: .hit(PipelineHit(
                            doc: doc, source: source, candidate: cand,
                            score: 0, statuses: statuses)))
                }
            case .instrumental:
                state = .instrumental
            case .empty:
                state = .failed("\(source.displayName): empty")
            }
        } catch {
            guard live(gen) else { return }
            state = .failed("\(source.displayName): \(error)")
        }
    }

    // MARK: - User actions (popover / menu)

    /// Popover pick: fetch the candidate, show it, persist the override.
    func pickCandidate(_ cand: LyricsSearchCandidate,
                       source: LyricsSource) {
        guard let track else { return }
        let gen = generation
        isManual = true; isCacheHit = false; isProvisional = false
        state = .loading
        fetchTask?.cancel()
        fetchTask = Task {
            await self.fetchCandidate(cand, source: source, track: track,
                                      gen: gen, cacheResult: false,
                                      persist: true)
        }
    }

    /// 重新搜索: bypass cache, run the pipeline, refresh the cache row.
    func research() {
        guard let track else { return }
        let gen = generation
        isCacheHit = false; isProvisional = false
        state = .loading
        fetchTask?.cancel()
        fetchTask = Task { await self.runPipeline(track: track, gen: gen) }
    }

    /// 恢复自动: drop the override and run the normal flow again.
    func clearOverride() {
        guard let track else { return }
        let gen = generation
        isManual = false
        state = .loading
        fetchTask?.cancel()
        fetchTask = Task {
            await self.store?.clearOverride(songKey: self.songKey)
            await self.resolve(track: track, gen: gen)
        }
    }

    // MARK: - Offset

    func bumpOffset(_ deltaMs: Int) {
        setOffset(trackOffsetMs + deltaMs)
    }

    func resetOffset() {
        setOffset(0)
    }

    private func setOffset(_ ms: Int) {
        trackOffsetMs = ms
        service?.trackOffsetMs = Double(ms)
        let key = songKey
        Task { await self.store?.setOffset(songKey: key, ms: ms) }
    }

    // MARK: - Apply helpers

    private func live(_ gen: Int) -> Bool { generation == gen }

    private func apply(hit: PipelineHit, gen: Int) {
        apply(doc: hit.doc, candidate: hit.candidate, source: hit.source,
              score: hit.score, statuses: hit.statuses,
              warnings: hit.warnings, gen: gen)
        backfill = hit.backfill
        cleaning = hit.cleaning
        quality = hit.quality
    }

    private func apply(doc: LyricsDocument,
                       candidate: LyricsSearchCandidate?,
                       source: LyricsSource?, score: Double?,
                       statuses: [SourceReport], warnings: [String],
                       gen: Int) {
        guard live(gen) else { return }
        chosen = candidate
        chosenSource = source
        chosenScore = score
        self.statuses = statuses
        self.warnings = warnings
        state = .loaded(doc)
    }

    private func apply(result: PipelineResult, gen: Int) {
        guard live(gen) else { return }
        switch result {
        case .hit(let hit):
            apply(hit: hit, gen: gen)
        case .instrumental(let statuses):
            self.statuses = statuses
            state = .instrumental
        case .noResult(let reasons, let statuses):
            self.statuses = statuses
            state = .noResult(reasons)
        case .failed(let statuses):
            self.statuses = statuses
            state = .failed(
                statuses.compactMap { r -> String? in
                    guard case .error(let e) = r.status else { return nil }
                    return "\(r.source.displayName): \(e)"
                }.first ?? "all sources failed")
        }
    }
}

private extension PipelineResult {
    var kindName: String {
        switch self {
        case .hit: "hit"
        case .instrumental: "instrumental"
        case .noResult: "noResult"
        case .failed: "failed"
        }
    }
}
