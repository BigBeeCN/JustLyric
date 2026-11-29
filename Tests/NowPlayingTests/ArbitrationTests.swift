import Testing
import Foundation
@testable import NowPlaying

/// Spotify Connect arbitration: the desktop client claims now-playing + AS
/// `playing` while the web player produces the audio.
struct PlayerArbitratorTests {

    private let arb = PlayerArbitrator()
    private let sp = "com.spotify.client"
    private let chrome = "com.google.Chrome"

    private func snap(bundle: String, playing: Bool,
                      received: Double = 0) -> MRSnapshot {
        var state: [String: Any] = [
            "bundleIdentifier": bundle, "playing": playing,
            "playbackRate": playing ? 1.0 : 0.0,
            "elapsedTimeMicros": 10_000_000.0,
            "timestampEpochMicros": 1_800_000_000_000_000.0,
        ]
        state["title"] = "T"
        return MRSnapshot(state: state, receivedHost: received)
    }

    private func table(_ entries: [MRSnapshot]) -> [String: MRSnapshot] {
        var t: [String: MRSnapshot] = [:]
        for e in entries { t[e.effectiveBundleID ?? ""] = e }
        return t
    }

    private func run(mrNowPlaying: String?,
                     claimsPlaying: @escaping (String) -> Bool,
                     audio: Set<String>,
                     table: [String: MRSnapshot],
                     notOutputtingSince: Double? = nil,
                     remoteSilentSince: Double? = nil,
                     processAlive: @escaping (String) -> Bool = { _ in true },
                     previous: Arbitration? = nil,
                     now: Double) -> Arbitration {
        arb.arbitrate(
            mrNowPlaying: mrNowPlaying, claimsPlaying: claimsPlaying,
            audio: audio, table: table,
            notOutputtingSince: notOutputtingSince,
            remoteSilentSince: remoteSilentSince,
            processAlive: processAlive, previous: previous, now: now)
    }

    // MARK: - Entry

    @Test func claimantSilentRemoteWins() {
        // (a) Spotify claims playing, silent ≥1.5 s, Chrome playing+outputting.
        let a = run(
            mrNowPlaying: sp,
            claimsPlaying: { $0 == sp ? true
                : self.table([snap(bundle: chrome, playing: true)])[$0]?.playing ?? false },
            audio: ["com.google.Chrome.helper"],
            table: table([snap(bundle: sp, playing: true),
                          snap(bundle: chrome, playing: true)]),
            notOutputtingSince: 100.0, now: 102.0)
        #expect(a.bundle == chrome)
        #expect(a.mode == .connectRemote(from: sp))
    }

    @Test func debounceKeepsClaimant() {
        // (b) silent only 0.5 s ⇒ stays normal.
        let a = run(
            mrNowPlaying: sp,
            claimsPlaying: { _ in true },
            audio: ["com.google.Chrome.helper"],
            table: table([snap(bundle: sp, playing: true),
                          snap(bundle: chrome, playing: true)]),
            notOutputtingSince: 101.5, now: 102.0)
        #expect(a == Arbitration(bundle: sp, mode: .normal))
    }

    @Test func outputtingClaimantKeepsNormal() {
        // (c) Spotify outputting ⇒ normal even if Chrome's entry says playing.
        let a = run(
            mrNowPlaying: sp,
            claimsPlaying: { _ in true },
            audio: [sp, "com.google.Chrome.helper"],
            table: table([snap(bundle: sp, playing: true),
                          snap(bundle: chrome, playing: true)]),
            now: 102.0)
        #expect(a == Arbitration(bundle: sp, mode: .normal))
    }

    @Test func pausedClaimantNoRemote() {
        // (d) Spotify paused ⇒ no remote switch even with Chrome playing.
        let a = run(
            mrNowPlaying: sp,
            claimsPlaying: { _ in false },
            audio: ["com.google.Chrome.helper"],
            table: table([snap(bundle: sp, playing: false),
                          snap(bundle: chrome, playing: true)]),
            notOutputtingSince: 100.0, now: 102.0)
        #expect(a == Arbitration(bundle: sp, mode: .normal))
    }

    @Test func noRemoteCandidateStaysNormal() {
        // Claimant silent but no playing+outputting entry ⇒ stays normal.
        let a = run(
            mrNowPlaying: sp,
            claimsPlaying: { $0 == sp },
            audio: ["com.apple.WebKit.GPU"],
            table: table([snap(bundle: sp, playing: true)]),
            notOutputtingSince: 100.0, now: 102.0)
        #expect(a == Arbitration(bundle: sp, mode: .normal))
    }

    // MARK: - Sticky remote session

    private var remote: Arbitration {
        Arbitration(bundle: chrome, mode: .connectRemote(from: sp))
    }

    @Test func stickyThroughPause() {
        // Claimant paused, nobody outputting ⇒ remote session survives.
        let a = run(
            mrNowPlaying: sp,
            claimsPlaying: { _ in false },
            audio: [],
            table: table([snap(bundle: sp, playing: false),
                          snap(bundle: chrome, playing: false)]),
            remoteSilentSince: 90.0, previous: remote, now: 102.0)
        #expect(a == remote)
    }

    @Test func stickyThroughTrackGap() {
        // Claimant still playing, B silent only 3 s ⇒ stays remote.
        let a = run(
            mrNowPlaying: sp,
            claimsPlaying: { $0 == sp },
            audio: [],
            table: table([snap(bundle: sp, playing: true),
                          snap(bundle: chrome, playing: true)]),
            remoteSilentSince: 99.0, previous: remote, now: 102.0)
        #expect(a == remote)
    }

    @Test func claimantOutputExitsImmediately() {
        // (a) C outputs audio again ⇒ normal right away.
        let a = run(
            mrNowPlaying: sp,
            claimsPlaying: { $0 == sp },
            audio: [sp],
            table: table([snap(bundle: sp, playing: true),
                          snap(bundle: chrome, playing: true)]),
            previous: remote, now: 102.0)
        #expect(a == Arbitration(bundle: sp, mode: .normal))
    }

    @Test func remoteLingerExits() {
        // (c) C claims playing but B silent ≥10 s ⇒ Connect moved elsewhere.
        let a = run(
            mrNowPlaying: sp,
            claimsPlaying: { $0 == sp },
            audio: [],
            table: table([snap(bundle: sp, playing: true),
                          snap(bundle: chrome, playing: true)]),
            remoteSilentSince: 91.0, previous: remote, now: 102.0)
        #expect(a == Arbitration(bundle: sp, mode: .normal))
    }

    @Test func thirdPartyNowPlayingExits() {
        // (b) now-playing moved to a bundle that is neither C nor B.
        let a = run(
            mrNowPlaying: "com.apple.Music",
            claimsPlaying: { _ in true },
            audio: ["com.apple.Music"],
            table: table([snap(bundle: chrome, playing: true)]),
            previous: remote, now: 102.0)
        #expect(a == Arbitration(bundle: "com.apple.Music", mode: .normal))
    }

    @Test func remoteProcessGoneExits() {
        // (d) B's process is gone.
        let a = run(
            mrNowPlaying: sp,
            claimsPlaying: { $0 == sp },
            audio: [],
            table: table([snap(bundle: sp, playing: true)]),
            processAlive: { $0 != self.chrome },
            previous: remote, now: 102.0)
        #expect(a == Arbitration(bundle: sp, mode: .normal))
    }

    @Test func remoteBecomingClaimantStaysRemote() {
        // MR now-playing flipping to B itself is not a third party.
        let a = run(
            mrNowPlaying: chrome,
            claimsPlaying: { _ in true },
            audio: ["com.google.Chrome.helper"],
            table: table([snap(bundle: chrome, playing: true)]),
            previous: remote, now: 102.0)
        #expect(a == remote)
    }
}

struct AudioMappingTests {

    @Test func helperBundlesMapToParent() {
        #expect(AudioActivityMonitor.parentPlayer(
            forAudioBundle: "com.google.Chrome.helper") == "com.google.Chrome")
        #expect(AudioActivityMonitor.parentPlayer(
            forAudioBundle: "com.microsoft.edgemac.helper")
                == "com.microsoft.edgemac")
        #expect(AudioActivityMonitor.parentPlayer(
            forAudioBundle: "com.apple.WebKit.GPU") == "com.apple.Safari")
        #expect(AudioActivityMonitor.parentPlayer(
            forAudioBundle: "com.spotify.client") == nil)
        #expect(AudioActivityMonitor.parentPlayer(
            forAudioBundle: "com.helperless.app") == nil)
    }

    @Test func isOutputtingMatches() {
        let audio: Set<String> = ["com.google.Chrome.helper",
                                  "com.apple.WebKit.GPU",
                                  "com.xiaomi.hyperConnect"]
        #expect(AudioActivityMonitor.isOutputting(
            player: "com.google.Chrome", audioBundles: audio))
        #expect(AudioActivityMonitor.isOutputting(
            player: "com.apple.Safari", audioBundles: audio))
        #expect(!AudioActivityMonitor.isOutputting(
            player: "com.spotify.client", audioBundles: audio))
        // WebKit.GPU belongs to Safari only — not to an arbitrary claimant.
        #expect(!AudioActivityMonitor.isOutputting(
            player: "com.spotify.client",
            audioBundles: ["com.apple.WebKit.GPU"]))
        #expect(AudioActivityMonitor.isOutputting(
            player: "com.spotify.client",
            audioBundles: ["com.spotify.client"]))
    }
}
