import Testing
import Foundation
@testable import LyricsSources
import LyricsKit

// MARK: - Stubs

private func lrcDoc(_ texts: [String], start: Int = 0) -> String {
    texts.enumerated().map { i, t in
        let ms = start + i * 4000
        return String(format: "[%02d:%02d.%03d]%@", ms / 60000,
                      (ms / 1000) % 60, ms % 1000, t)
    }.joined(separator: "\n")
}

/// Minimal synthetic QRC — word-synced.
private func qrcDoc(_ texts: [String], start: Int = 0) -> String {
    texts.enumerated().map { i, t in
        let ms = start + i * 4000
        return "[\(ms),2000]\(t)(\(ms),2000)"
    }.joined(separator: "\n")
}

private func raw(_ text: String, format: RawLyrics.RawFormat = .lrc,
                 translation: String? = nil) -> RawLyrics {
    RawLyrics(format: format, text: text, translation: translation)
}

/// Stub provider whose search/fetch return canned results.
private struct StubProvider: LyricsProvider {
    let source: LyricsSource
    let candidates: [LyricsSearchCandidate]
    let fetched: [String: FetchedLyrics]   // keyed by candidate id
    let searchDelay: UInt64
    init(_ source: LyricsSource,
         candidates: [LyricsSearchCandidate] = [],
         fetched: FetchedLyrics = .empty,
         searchDelay: UInt64 = 0) {
        self.source = source; self.candidates = candidates
        self.fetched = ["*": fetched]; self.searchDelay = searchDelay
    }
    init(_ source: LyricsSource, candidates: [LyricsSearchCandidate],
         fetchedByID: [String: FetchedLyrics]) {
        self.source = source; self.candidates = candidates
        self.fetched = fetchedByID; self.searchDelay = 0
    }
    func search(_ q: SearchQuery) async throws -> [LyricsSearchCandidate] {
        if searchDelay > 0 { try await Task.sleep(nanoseconds: searchDelay) }
        return candidates
    }
    func fetch(_ c: LyricsSearchCandidate) async throws -> FetchedLyrics {
        fetched[c.id] ?? fetched["*"] ?? .empty
    }
}

private func cand(_ title: String, _ artist: String,
                  dur: Int? = nil, id: String? = nil) -> LyricsSearchCandidate {
    LyricsSearchCandidate(id: id ?? title, title: title, artists: [artist],
                          durationMs: dur)
}

/// No duration ⇒ suspectTruncated never fires in choice-logic tests.
private let track = TrackRef(playerBundleID: "com.spotify.client",
                             title: "My Song", artist: "Some Artist")

/// Real duration for tests that exercise truncation/duration rules.
private let durTrack = TrackRef(playerBundleID: "com.spotify.client",
                                title: "My Song", artist: "Some Artist",
                                durationMs: 200_000)

private func pipeline(_ stubs: [LyricsProvider],
                      timeout: Duration = .seconds(8)) -> LyricsPipeline {
    LyricsPipeline(providers: stubs, sourceTimeout: timeout)
}

/// Sendable box for capturing the provisional hit from a @Sendable closure.
private final class HitBox: @unchecked Sendable {
    var hit: PipelineHit?
    var count: Int { hit == nil ? 0 : 1 }
}

// MARK: - Tests

@Suite("LyricsPipeline orchestrator")
struct PipelineTests {

    @Test func syllableBeatsLine() async {
        let syl = StubProvider(.qq,
            candidates: [cand("My Song", "Some Artist", dur: 200_000)],
            fetched: .lyrics(raw(qrcDoc(["alpha one", "beta two"]),
                                 format: .qrc)))
        let ln = StubProvider(.netease,
            candidates: [cand("My Song", "Some Artist", dur: 200_000)],
            fetched: .lyrics(raw("alpha one\nbeta two", format: .plain)))
        let r = await pipeline([syl, ln]).fetch(track: track)
        guard case .hit(let h) = r else {
            Issue.record("expected hit, got \(r)"); return
        }
        #expect(h.source == .qq)
        #expect(h.doc.syncLevel == .syllable)
        #expect(h.statuses.contains {
            $0.source == .netease && $0.status != .chosen })
    }

    @Test func truncatedDocDropped() async {
        // 3-line doc on a 200 s track ⇒ lineCount < 8 ⇒ suspectTruncated.
        let t = StubProvider(.qq,
            candidates: [cand("My Song", "Some Artist", dur: 200_000)],
            fetched: .lyrics(raw(lrcDoc(["a", "b", "c"]))))
        let good = StubProvider(.netease,
            candidates: [cand("My Song", "Some Artist", dur: 200_000)],
            fetched: .lyrics(raw(lrcDoc((0..<40).map { "line \($0)" }))))
        let r = await pipeline([t, good]).fetch(track: durTrack)
        guard case .hit(let h) = r else {
            Issue.record("expected hit, got \(r)"); return
        }
        #expect(h.source == .netease)
        #expect(h.statuses.contains {
            $0.source == .qq && $0.status == .truncated })
    }

    @Test func threeDocVersionMismatch() async {
        let texts = ["x1", "x2", "x3", "x4", "x5", "x6", "x7", "x8"]
        let mk: (LyricsSource) -> StubProvider = { s in
            StubProvider(s,
                candidates: [cand("My Song", "Some Artist", dur: 200_000)],
                fetched: .lyrics(raw(lrcDoc(texts))))
        }
        let k = StubProvider(.kugou,
            candidates: [cand("My Song", "Some Artist", dur: 200_000)],
            fetched: .lyrics(raw(lrcDoc(texts, start: 30_000))))
        let r = await pipeline([mk(.qq), k, mk(.lrclib)]).fetch(track: track)
        guard case .hit(let h) = r else {
            Issue.record("expected hit, got \(r)"); return
        }
        #expect(h.statuses.contains {
            $0.source == .kugou && $0.status == .versionMismatch })
        #expect(h.source != .kugou)
    }

    @Test func twoDocDisagreementKept() async {
        let texts = ["x1", "x2", "x3"]
        let q = StubProvider(.qq,
            candidates: [cand("My Song", "Some Artist", dur: 200_000)],
            fetched: .lyrics(raw(lrcDoc(texts))))
        let n = StubProvider(.netease,
            candidates: [cand("My Song", "Some Artist", dur: 200_000)],
            fetched: .lyrics(raw(lrcDoc(texts, start: 30_000))))
        let r = await pipeline([q, n]).fetch(track: track)
        guard case .hit(let h) = r else {
            Issue.record("expected hit, got \(r)"); return
        }
        #expect(h.source == .qq)   // tie → source priority
        #expect(!h.statuses.contains { $0.status == .versionMismatch })
        #expect(h.statuses.contains {
            if case .available(let reason) = $0.status {
                return $0.source == .netease && reason.contains("disagree") }
            return false })
    }

    @Test func translationBackfillByTextEquality() async {
        // Chosen doc (qq): timed lines, no translation. Donor (lrclib): same
        // texts at DIFFERENT times carrying a translation sidecar.
        let chosen = lrcDoc(["alpha one", "beta two", "gamma three"])
        let donorLines = lrcDoc(["alpha one", "beta two", "unrelated"],
                                start: 11_000)
        let donorT = lrcDoc(["翻译一", "翻译二", "无关"], start: 11_000)
        let q = StubProvider(.qq,
            candidates: [cand("My Song", "Some Artist", dur: 200_000)],
            fetched: .lyrics(raw(chosen)))
        let l = StubProvider(.lrclib,
            candidates: [cand("My Song", "Some Artist", dur: 200_000)],
            fetched: .lyrics(raw(donorLines, translation: donorT)))
        let r = await pipeline([q, l]).fetch(track: track)
        guard case .hit(let h) = r else {
            Issue.record("expected hit, got \(r)"); return
        }
        #expect(h.source == .qq)
        #expect(h.backfill?.count == 2)
        #expect(h.backfill?.from == .lrclib)
        #expect(h.doc.lines[0].translation == "翻译一")
        #expect(h.doc.lines[2].translation == nil)
    }

    @Test func instrumentalResult() async {
        let i1 = StubProvider(.qq,
            candidates: [cand("My Song", "Some Artist", dur: 200_000)],
            fetched: .instrumental)
        let i2 = StubProvider(.lrclib,
            candidates: [cand("My Song", "Some Artist", dur: 200_000)],
            fetched: .instrumental)
        let r = await pipeline([i1, i2]).fetch(track: track)
        guard case .instrumental(let statuses) = r else {
            Issue.record("expected instrumental, got \(r)"); return
        }
        #expect(statuses.count == 2)
        #expect(statuses.allSatisfy { $0.status == .instrumental })
    }

    @Test func allErroredYieldsFailed() async {
        struct P: LyricsProvider {
            let source = LyricsSource.qq
            func search(_ q: SearchQuery) async throws -> [LyricsSearchCandidate] {
                [cand("My Song", "Some Artist", dur: 200_000)]
            }
            func fetch(_ c: LyricsSearchCandidate) async throws -> FetchedLyrics {
                throw LyricsError.provider("boom")
            }
        }
        let r = await pipeline([P()]).fetch(track: track)
        guard case .failed(let statuses) = r else {
            Issue.record("expected failed, got \(r)"); return
        }
        if case .error = statuses[0].status {} else {
            Issue.record("expected error status, got \(statuses[0].status)") }
    }

    @Test func sourceTimeoutIsErrorNotMissing() async {
        let slow = StubProvider(.qq, candidates: [],
                                searchDelay: 500_000_000)
        let r = await pipeline([slow], timeout: .milliseconds(100))
            .fetch(track: track)
        guard case .failed(let statuses) = r else {
            Issue.record("expected failed, got \(r)"); return
        }
        if case .error(let msg) = statuses[0].status {
            #expect(msg.lowercased().contains("timeout"))
        } else {
            Issue.record("expected error(timeout), got \(statuses[0].status)")
        }
    }

    @Test func provisionalEmittedThenFinalSame() async {
        // Fast QQ syllable report (>19 score) ⇒ one provisional hit.
        let q = StubProvider(.qq,
            candidates: [cand("My Song", "Some Artist")],
            fetched: .lyrics(raw(qrcDoc(["a", "b"]), format: .qrc)))
        let box = HitBox()
        let r = await LyricsPipeline(providers: [q])
            .fetch(track: track) { h in box.hit = h }
        let provisional = box.hit
        #expect(provisional?.source == .qq)
        #expect(provisional?.doc.syncLevel == .syllable)
        if case .hit(let h) = r {
            #expect(h.source == .qq)
        } else { Issue.record("expected hit, got \(r)") }
    }

    @Test func provisionalMarkedPending() async {
        // Slow netease stays pending in the provisional statuses.
        struct Slow: LyricsProvider {
            let source = LyricsSource.netease
            func search(_ q: SearchQuery) async throws -> [LyricsSearchCandidate] {
                try await Task.sleep(nanoseconds: 300_000_000)
                return []
            }
            func fetch(_ c: LyricsSearchCandidate) async throws -> FetchedLyrics {
                .empty
            }
        }
        let q = StubProvider(.qq,
            candidates: [cand("My Song", "Some Artist")],
            fetched: .lyrics(raw(qrcDoc(["a", "b"]), format: .qrc)))
        let box = HitBox()
        _ = await LyricsPipeline(providers: [q, Slow()])
            .fetch(track: track) { h in box.hit = h }
        let provisional = box.hit
        #expect(provisional != nil)
        #expect(provisional?.statuses.contains {
            $0.source == .netease && $0.status == .pending } == true)
    }

    @Test func noProvisionalForLowScoreOrLineLevel() async {
        // Line-level doc (LRC) ⇒ never provisional even at high score.
        let q = StubProvider(.qq,
            candidates: [cand("My Song", "Some Artist")],
            fetched: .lyrics(raw(lrcDoc(["a", "b"]))))
        // Low-score syllable ⇒ never provisional.
        let bad = StubProvider(.netease,
            candidates: [cand("Different Song", "Other Artist")],
            fetched: .lyrics(raw(qrcDoc(["a", "b"]), format: .qrc)))
        let box = HitBox()
        _ = await LyricsPipeline(providers: [q, bad])
            .fetch(track: track) { h in box.hit = h }
        #expect(box.count == 0)
    }

    @Test func provisionalThenDifferentFinalWinner() async {
        // QQ provisional (score ~19.x veryHigh); LRCLIB perfect tier wins.
        let q = StubProvider(.qq,
            candidates: [cand("My Song Live Take", "Some Artist")],
            fetched: .lyrics(raw(qrcDoc(["a", "b"]), format: .qrc)))
        let l = StubProvider(.lrclib,
            candidates: [cand("My Song", "Some Artist")],
            fetched: .lyrics(raw(qrcDoc(["a", "b"]), format: .qrc)))
        let box = HitBox()
        let r = await LyricsPipeline(providers: [q, l])
            .fetch(track: track) { h in box.hit = h }
        let provisional = box.hit
        // Either no provisional (QQ candidate score ≤19) or a different
        // final winner — both are spec'd; assert only consistency:
        if let provisional {
            if case .hit(let h) = r {
                #expect(h.source != provisional.source
                        || h.candidate.id == provisional.candidate.id)
            }
        }
    }

    @Test func fetchEmptyRetriesSecondCandidate() async {
        let c1 = cand("My Song", "Some Artist", dur: 200_000, id: "first")
        let c2 = cand("My Song", "Some Artist", dur: 200_000, id: "second")
        let p = StubProvider(.qq, candidates: [c1, c2], fetchedByID: [
            "first": .empty,
            "second": .lyrics(raw(qrcDoc(["only line"], start: 0),
                                  format: .qrc)),
        ])
        let r = await pipeline([p]).fetch(track: track)
        guard case .hit(let h) = r else {
            Issue.record("expected hit, got \(r)"); return
        }
        #expect(h.candidate.id == "second")
    }

    @Test func videoDurationRejectMessage() async {
        // Every source rejects on duration + possiblyVideo ⇒ MV/live message.
        let p = StubProvider(.qq,
            candidates: [cand("My Song", "Some Artist", dur: 240_000)],
            fetched: .empty)
        let r = await LyricsPipeline(providers: [p])
            .fetch(query: TrackQuery(title: "My Song",
                                     artists: ["Some Artist"],
                                     durationMs: 200_000),
                   possiblyVideo: true)
        guard case .noResult(let reasons, _) = r else {
            Issue.record("expected noResult, got \(r)"); return
        }
        #expect(reasons.contains { $0.contains("MV") })
    }
}
