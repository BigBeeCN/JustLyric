import Foundation
import LyricsKit
import LyricsSources

/// Fetches lyrics for the current track. Driven by the view on
/// `NowPlayingService.trackGeneration` changes; a generation token drops
/// late results from the previous track.
@MainActor @Observable
final class LyricsSession {
    enum State {
        case idle
        case loading
        case loaded(LyricsDocument)
        case noResult([String])
        case failed(String)
    }

    private(set) var state: State = .idle
    private(set) var fetchMs: Int?
    private(set) var chosen: LyricsSearchCandidate?
    private(set) var chosenScore: Int?
    /// (candidate title — artist, reject reason) for the HUD.
    private(set) var rejections: [(String, String)] = []
    private(set) var cleaning: CleaningReport?
    private(set) var quality: Quality?

    private var fetchTask: Task<Void, Never>?
    private var generation = 0
    private let service = LyricsService()

    func trackChanged(_ track: TrackRef?, serviceGeneration: Int) {
        generation = serviceGeneration
        fetchTask?.cancel()
        fetchMs = nil
        chosen = nil
        chosenScore = nil
        rejections = []
        cleaning = nil
        quality = nil

        guard let track, !track.title.isEmpty else {
            state = .idle
            return
        }
        state = .loading
        let query = TrackQuery(track: track)
        let gen = generation
        fetchTask = Task {
            let report = await service.fetch(query)
            guard !Task.isCancelled, self.generation == gen else { return }
            self.fetchMs = report.elapsedMs
            self.cleaning = report.cleaning
            self.quality = report.quality
            self.rejections = report.evaluations.compactMap { e in
                guard case .rejected(let r) = e.outcome else { return nil }
                return ("\(e.candidate.title) — \(e.candidate.artists.joined(separator: ", "))", r)
            }
            switch report.result {
            case .hit(let doc, let cand, let score):
                self.chosen = cand
                self.chosenScore = score
                self.state = .loaded(doc)
            case .noResult(let reasons):
                self.state = .noResult(reasons)
            case .failed(let err):
                self.state = .failed(String(describing: err))
            }
        }
    }
}
