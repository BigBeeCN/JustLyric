import Testing
import Foundation
@testable import LyricsSources
import LyricsKit

private func cand(_ title: String, _ artists: String,
                  _ durMs: Int? = nil) -> LyricsSearchCandidate {
    LyricsSearchCandidate(
        id: title, title: title,
        artists: artists.components(separatedBy: "&"), durationMs: durMs)
}

struct CandidateSelectorTests {

    @Test func nutsPicksRainyBear() {
        // Real candidate pair from the acceptance list: same title+artist+dur,
        // must pick the rainy bear variant over lil skil.
        let query = TrackQuery(title: "nuts",
                               artists: ["Lil Peep", "rainy bear"],
                               durationMs: 85_360)
        let cands = [
            LyricsSearchCandidate(id: "a", title: "Nuts (Prod. Willie G)",
                                  artists: ["Lil Peep", "lil skil"],
                                  durationMs: 85_000),
            LyricsSearchCandidate(id: "b", title: "nuts (Explicit)",
                                  artists: ["Lil Peep", "rainy bear", "Gustav Åhr"],
                                  durationMs: 85_000),
        ]
        guard case .pick(let i, _, let evals) =
                CandidateSelector.select(cands, for: query) else {
            Issue.record("expected pick"); return
        }
        #expect(i == 1)
        #expect(evals.count == 2)
    }

    @Test func aicuoRejectsLive() {
        let query = TrackQuery(title: "愛錯", artists: ["王力宏"],
                               durationMs: 238_847)
        let cands = [
            cand("爱错(Live)", "王力宏", 243_530),
            cand("爱错", "王力宏", 238_000),
        ]
        guard case .pick(let i, _, let evals) =
                CandidateSelector.select(cands, for: query) else {
            Issue.record("expected pick"); return
        }
        #expect(i == 1)
        if case .rejected(let r) = evals[0].outcome {
            #expect(r.contains("live"))
        } else {
            Issue.record("Live candidate should be rejected, got \(evals[0].outcome)")
        }
    }

    @Test func naliDuShiNiRejectsLoweredCover() {
        let query = TrackQuery(title: "哪里都是你", artists: ["队长"],
                               durationMs: 222_695)
        let cands = [
            cand("哪里都是你 (降调版)", "泽啧子", 222_000),
            cand("哪里都是你", "队长", 222_000),
        ]
        guard case .pick(let i, _, _) =
                CandidateSelector.select(cands, for: query) else {
            Issue.record("expected pick"); return
        }
        #expect(i == 1)
    }

    @Test func durationRejectsBeyond8s() {
        let query = TrackQuery(title: "x", artists: ["a"], durationMs: 100_000)
        let cands = [cand("x", "a", 110_000)]
        guard case .noMatch(let reasons, _) =
                CandidateSelector.select(cands, for: query) else {
            Issue.record("expected noMatch"); return
        }
        #expect(reasons.first?.contains("duration") == true)
    }

    @Test func tiesKeepSearchOrder() {
        let query = TrackQuery(title: "x", artists: ["a"], durationMs: nil)
        let cands = [cand("x", "a", nil), cand("x", "a", nil)]
        guard case .pick(let i, _, _) =
                CandidateSelector.select(cands, for: query) else {
            Issue.record("expected pick"); return
        }
        #expect(i == 0)
    }

    @Test func albumTiebreakPicksMatchingAlbum() {
        // AS artist reports only "Lil Peep" — the lil skil and rainy bear
        // versions tie on title+artist; the album match must break the tie.
        let query = TrackQuery(title: "nuts", artists: ["Lil Peep"],
                               album: "HELLBOY", durationMs: nil)
        let cands = [
            LyricsSearchCandidate(id: "a", title: "Nuts (Prod. Willie G)",
                                  artists: ["Lil Peep", "lil skil"],
                                  album: "Nuts - Single", durationMs: 85_000),
            LyricsSearchCandidate(id: "b", title: "nuts (Explicit)",
                                  artists: ["Lil Peep", "rainy bear"],
                                  album: "HELLBOY", durationMs: 85_000),
        ]
        guard case .pick(let i, _, _) =
                CandidateSelector.select(cands, for: query) else {
            Issue.record("expected pick"); return
        }
        #expect(i == 1)
    }

    @Test func normalizationFolds() {
        #expect(CandidateSelector.normalizeTitle("Nuts (Explicit)") == "nuts")
        #expect(CandidateSelector.normalizeTitle("愛錯") ==
                CandidateSelector.normalizeTitle("爱错"))
        #expect(CandidateSelector.artistSet(["Lil Peep", "rainy bear"])
                .contains("lilpeep"))
        #expect(CandidateSelector.artistSet(["A x B", "C feat. D"])
            == ["a", "b", "c", "d"])
    }
}

struct LiveQQFetchTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE_TESTS"] == "1"))
    func shapeOfYouFetches() async throws {
        let report = await LyricsService().fetch(
            TrackQuery(title: "Shape of You", artists: ["Ed Sheeran"],
                       durationMs: 233_713))
        guard case .hit(let doc, _, _) = report.result else {
            Issue.record("expected hit, got \(report.result)"); return
        }
        #expect(doc.lines.count >= 50)
    }
}
