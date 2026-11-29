import Foundation
import LyricsKit
import LyricsSources

/// Fetches lyrics for the current track via the multi-source pipeline.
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

    private var fetchTask: Task<Void, Never>?
    private var generation = 0
    private let service = LyricsService()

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
            case .error(let e): s = "error: \(e)"
            }
            return "\(r.source.displayName)：\(s)"
        }
    }

    func trackChanged(_ track: TrackRef?, serviceGeneration: Int) {
        generation = serviceGeneration
        fetchTask?.cancel()
        fetchMs = nil
        chosen = nil
        chosenSource = nil
        chosenScore = nil
        statuses = []
        warnings = []
        backfill = nil
        cleaning = nil
        quality = nil

        guard let track, !track.title.isEmpty else {
            state = .idle
            return
        }
        state = .loading
        let gen = generation
        fetchTask = Task {
            let report = await service.fetch(track: track)
            guard !Task.isCancelled, self.generation == gen else { return }
            self.fetchMs = report.elapsedMs
            switch report.result {
            case .hit(let hit):
                self.chosen = hit.candidate
                self.chosenSource = hit.source
                self.chosenScore = hit.score
                self.statuses = hit.statuses
                self.warnings = hit.warnings
                self.backfill = hit.backfill
                self.cleaning = hit.cleaning
                self.quality = hit.quality
                self.state = .loaded(hit.doc)
            case .instrumental(let statuses):
                self.statuses = statuses
                self.state = .instrumental
            case .noResult(let reasons, let statuses):
                self.statuses = statuses
                self.state = .noResult(reasons)
            case .failed(let statuses):
                self.statuses = statuses
                self.state = .failed(
                    statuses.compactMap { r -> String? in
                        guard case .error(let e) = r.status else { return nil }
                        return "\(r.source.displayName): \(e)"
                    }.first ?? "all sources failed")
            }
        }
    }
}
