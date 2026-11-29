import Testing
import Foundation
@testable import NowPlaying
import LyricsKit

struct PayloadMergerTests {
    private func line(_ s: String) -> Data { Data(s.utf8) }

    @Test func mergeDiffAndNullDeletion() {
        var m = PayloadMerger()
        // Recorded stream shape (artwork keys stripped).
        _ = m.feed(line: line("""
        {"type":"data","diff":false,"payload":{"playbackRate":1,"timestampEpochMicros":1795764425141850,"durationMicros":251713000,"elapsedTimeMicros":90774000,"playing":true,"bundleIdentifier":"com.spotify.client","title":"Bad Habits","artist":"Delaney Jane"}}
        """))
        #expect(m.state["title"] as? String == "Bad Habits")
        #expect(m.state["elapsedTimeMicros"] as? Int == 90774000)

        _ = m.feed(line: line("""
        {"type":"data","diff":true,"payload":{"elapsedTimeMicros":91000000,"artist":null}}
        """))
        #expect(m.state["elapsedTimeMicros"] as? Int == 91000000)
        #expect(m.state["artist"] == nil, "null in a diff must delete the key")
        #expect(m.state["title"] as? String == "Bad Habits")

        // diff=false replaces everything.
        _ = m.feed(line: line("""
        {"type":"data","diff":false,"payload":{"title":"Other","playing":true}}
        """))
        #expect(m.state["title"] as? String == "Other")
        #expect(m.state["elapsedTimeMicros"] == nil)
    }

    @Test func snapshotParsesMicros() {
        var m = PayloadMerger()
        _ = m.feed(line: line("""
        {"type":"data","diff":false,"payload":{"playbackRate":1,"timestampEpochMicros":1795764425141850,"durationMicros":251713000,"elapsedTimeMicros":90774000,"playing":true,"bundleIdentifier":"com.spotify.client","parentApplicationBundleIdentifier":"com.spotify.parent","title":"Bad Habits"}}
        """))
        let s = MRSnapshot(state: m.state, receivedHost: 1_000_000)
        #expect(s.elapsedSec == 90.774)
        #expect(s.durationMs == 251_713)
        #expect(s.timestampEpochSec == 1_795_764_425.141850)
        #expect(s.anchorHost != nil)
        #expect(s.effectiveBundleID == "com.spotify.parent")
        #expect(s.playing == true)
    }
}

struct AnchorSanitizerTests {
    private func snap(elapsed: Double, anchorHost: Double, recv: Double,
                      playing: Bool = true, rate: Double = 1) -> MRSnapshot {
        MRSnapshot(state: [
            "elapsedTimeMicros": NSNumber(value: elapsed * 1e6),
            "timestampEpochMicros": NSNumber(value:
                (Date().timeIntervalSince1970 - (recv - anchorHost)) * 1e6),
            "playbackRate": NSNumber(value: rate),
            "playing": NSNumber(value: playing),
        ], receivedHost: recv)
    }

    @Test func rebadgeKeepsPreviousAnchor() {
        var s = AnchorSanitizer()
        let first = s.evaluate(snap(elapsed: 10, anchorHost: 100, recv: 100))
        #expect(first != nil)
        // Same elapsed, later timestamp, still playing → keep prev (nil).
        let rebadge = s.evaluate(snap(elapsed: 10, anchorHost: 100.8, recv: 101))
        #expect(rebadge == nil)
        // A real new anchor is accepted.
        let next = s.evaluate(snap(elapsed: 11.2, anchorHost: 101.9, recv: 102))
        #expect(next != nil)
        #expect(next?.position == 11.2)
    }

    /// NetEase (2026-11-29 live stream): pause emits elapsed E with rate 0;
    /// resume re-emits the SAME E with a fresh timestamp, playing=true, rate 1.
    /// That is a real anchor, not a rebadge — rejecting it froze the lyrics.
    @Test func resumeWithUnchangedElapsedIsAccepted() {
        var s = AnchorSanitizer()
        _ = s.evaluate(snap(elapsed: 103.080687, anchorHost: 100, recv: 100,
                            playing: false, rate: 0))
        let resume = s.evaluate(snap(elapsed: 103.080687, anchorHost: 108.4,
                                     recv: 108.5))
        #expect(resume != nil)
        #expect(resume?.playing == true)
        #expect(abs((resume?.host ?? 0) - 108.4) < 0.001)
        // A rebadge *after* the resume (still playing) is still suppressed.
        let rebadge = s.evaluate(snap(elapsed: 103.080687, anchorHost: 109.2,
                                      recv: 109.3))
        #expect(rebadge == nil)
    }

    @Test func staleElapsedZeroUsesReceiveTime() {
        var s = AnchorSanitizer()
        _ = s.evaluate(snap(elapsed: 10, anchorHost: 100, recv: 100))
        // elapsed=0 pinned to an *older* timestamp → anchor at receive time.
        let stale = s.evaluate(snap(elapsed: 0, anchorHost: 90, recv: 110))
        #expect(stale != nil)
        #expect(stale?.host == 110)
        #expect(stale?.position == 0)
    }

    @Test func freshElapsedZeroIsAccepted() {
        var s = AnchorSanitizer()
        _ = s.evaluate(snap(elapsed: 10, anchorHost: 100, recv: 100))
        // elapsed=0 with a fresh (later) timestamp is a legitimate restart.
        let fresh = s.evaluate(snap(elapsed: 0, anchorHost: 110, recv: 110))
        #expect(fresh != nil)
        #expect(abs((fresh?.host ?? 0) - 110) < 0.001)  // epoch↔host µs drift
    }
}

struct TrackRefTests {
    @Test func keyStableAcrossMetadataNoise() {
        let a = TrackRef(playerBundleID: "com.spotify.client",
                         title: "Bad Habits", artist: "Delaney Jane",
                         album: "Dirty Pretty Things", durationMs: 251_713)
        let b = TrackRef(playerBundleID: "com.spotify.client",
                         title: "Bad Habits", artist: "Delaney Jane",
                         album: "Dirty Pretty Things", durationMs: 251_800)
        #expect(a.key == b.key)          // rounded to the same second
        let c = TrackRef(playerBundleID: "com.spotify.client",
                         title: "bad   habits ", artist: "Delaney Jane",
                         durationMs: 251_713)
        #expect(a.key == c.key)          // normalization
        #expect(a.looseKey == c.looseKey)
        let d = TrackRef(playerBundleID: "com.spotify.client",
                         title: "Bad Habits", artist: "Delaney Jane",
                         durationMs: nil)
        #expect(d.key != a.key)
        #expect(d.looseKey == a.looseKey)
    }
}

struct SameSongTests {
    private func ref(bundle: String = "com.spotify.client",
                     title: String, artist: String,
                     durationMs: Int? = nil) -> TrackRef {
        TrackRef(playerBundleID: bundle, title: title,
                 artist: artist, durationMs: durationMs)
    }

    @Test func artistSubsetIsSameSong() {
        // AS reports the primary artist only; MR carries the full line.
        #expect(NowPlayingService.sameSong(
            ref(title: "Wolves", artist: "Selena Gomez", durationMs: 197_000),
            ref(title: "Wolves", artist: "Selena Gomez, Marshmello",
                durationMs: 197_000)))
    }

    @Test func featSuffixTitleIsSameSong() {
        #expect(NowPlayingService.sameSong(
            ref(title: "Symphony (feat. Zara Larsson)", artist: "Clean Bandit"),
            ref(title: "Symphony", artist: "Clean Bandit")))
    }

    @Test func durationDeltaMakesDifferent() {
        #expect(!NowPlayingService.sameSong(
            ref(title: "Song", artist: "A", durationMs: 200_000),
            ref(title: "Song", artist: "A", durationMs: 205_000)))
    }

    @Test func differentTitleIsDifferent() {
        #expect(!NowPlayingService.sameSong(
            ref(title: "Wolves", artist: "Selena Gomez"),
            ref(title: "Bad Liar", artist: "Selena Gomez")))
    }

    @Test func disjointArtistsAreDifferent() {
        #expect(!NowPlayingService.sameSong(
            ref(title: "Song", artist: "A"),
            ref(title: "Song", artist: "B")))
    }

    @MainActor @Test func playerSwitchSameSongNoGenerationBump() {
        // Chrome web player ↔ Spotify desktop must not refetch lyrics.
        let svc = NowPlayingService(adapterPaths: nil)
        svc.updateTrack(bundleID: "com.google.Chrome", title: "Wolves",
                        artist: "Selena Gomez, Marshmello",
                        album: nil, durationMs: 197_000)
        #expect(svc.trackGeneration == 1)
        svc.updateTrack(bundleID: "com.spotify.client", title: "Wolves",
                        artist: "Selena Gomez",
                        album: nil, durationMs: 197_000)
        #expect(svc.trackGeneration == 1)
        #expect(svc.track?.playerBundleID == "com.spotify.client")
        // The longer artist list wins.
        #expect(svc.track?.artist == "Selena Gomez, Marshmello")
        // A real track change still bumps.
        svc.updateTrack(bundleID: "com.spotify.client", title: "Bad Liar",
                        artist: "Selena Gomez",
                        album: nil, durationMs: 214_000)
        #expect(svc.trackGeneration == 2)
    }
}

struct ArtistMergeTests {
    @Test func unionPicksUpFeaturedArtists() {
        // nuts: AS reports only the primary artist; MR carries the full line.
        let merged = NowPlayingService.mergeArtists(
            asArtist: "Lil Peep", asTitle: "nuts",
            mrArtist: "Lil Peep & rainy bear", mrTitle: "nuts")
        #expect(merged == "Lil Peep, rainy bear")
    }

    @Test func noMergeWhenTitlesDiffer() {
        let merged = NowPlayingService.mergeArtists(
            asArtist: "Lil Peep", asTitle: "nuts",
            mrArtist: "Lil Peep & rainy bear", mrTitle: "beamer boy")
        #expect(merged == "Lil Peep")
    }

    @Test func splitHandlesFeatAndX() {
        #expect(NowPlayingService.splitArtists("A x B") == ["A", "B"])
        #expect(NowPlayingService.splitArtists("A feat. B") == ["A", "B"])
        #expect(NowPlayingService.splitArtists("A, B & C") == ["A", "B", "C"])
    }
}
