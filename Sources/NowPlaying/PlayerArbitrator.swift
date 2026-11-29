import Foundation

/// Who the service currently believes produces the audio.
public enum ArbitrationMode: Sendable, Hashable {
    /// The MR/AS claimant is the real player.
    case normal
    /// The claimant (e.g. com.spotify.client under Spotify Connect) reports
    /// playing but outputs no audio — a different app (the web player) does.
    case connectRemote(from: String)

    /// HUD/jlctl label.
    public var label: String {
        switch self {
        case .normal: return "normal"
        case .connectRemote(let from): return "connectRemote(from \(from))"
        }
    }
}

public struct Arbitration: Sendable, Hashable {
    /// Bundle the service should follow (nil = no active player).
    public var bundle: String?
    public var mode: ArbitrationMode

    public init(bundle: String?, mode: ArbitrationMode) {
        self.bundle = bundle
        self.mode = mode
    }
}

/// Pure Connect-remote arbitration — no I/O.
///
/// Enter `.connectRemote(from: C)` on B when the normal choice C (MR
/// now-playing claimant; AS fallback when the adapter is unhealthy — the
/// caller passes it as `mrNowPlaying`) claims playing but has produced no
/// CoreAudio output for ≥ `debounceSec`, and B is playing *and* outputting.
///
/// The session is sticky: while C stays silent we keep following B through
/// pauses and inter-track gaps. Exit to `.normal` when:
///   (a) C outputs audio again (local playback resumed — immediate),
///   (b) MR now-playing becomes a bundle that is neither C nor B,
///   (c) C still claims playing but B produced no audio for
///       ≥ `remoteLingerSec` (Connect moved to another device), or
///   (d) B's process is gone.
public struct PlayerArbitrator: Sendable {

    public var debounceSec = 1.5
    /// B may stay silent this long while C claims playing before the remote
    /// session is declared moved elsewhere.
    public var remoteLingerSec = 10.0

    public init() {}

    public func arbitrate(
        mrNowPlaying: String?,
        claimsPlaying: (String) -> Bool,
        audio: Set<String>,
        table: [String: MRSnapshot],
        notOutputtingSince: Double?,
        remoteSilentSince: Double?,
        processAlive: (String) -> Bool,
        previous: Arbitration?,
        now: Double
    ) -> Arbitration {
        // Sticky remote session — evaluate exits before re-entering.
        if let prev = previous,
           case .connectRemote(let c) = prev.mode, let b = prev.bundle {
            let cOutputting = AudioActivityMonitor.isOutputting(
                player: c, audioBundles: audio)
            let thirdParty = mrNowPlaying.map { $0 != c && $0 != b } ?? false
            let remoteMoved = claimsPlaying(c)
                && remoteSilentSince.map { now - $0 >= remoteLingerSec } ?? false
            if cOutputting || thirdParty || !processAlive(b) || remoteMoved {
                return Arbitration(bundle: mrNowPlaying, mode: .normal)
            }
            return prev
        }

        guard let chosen = mrNowPlaying else {
            return Arbitration(bundle: nil, mode: .normal)
        }
        // Claimant not even claiming playback ⇒ nothing to remote to.
        guard claimsPlaying(chosen) else {
            return Arbitration(bundle: chosen, mode: .normal)
        }
        let outputting = AudioActivityMonitor.isOutputting(
            player: chosen, audioBundles: audio)
        let debouncedSilent = !outputting
            && notOutputtingSince.map { now - $0 >= debounceSec } ?? false
        guard debouncedSilent else {
            return Arbitration(bundle: chosen, mode: .normal)
        }
        // Freshest table entry that is playing and outputting, ≠ claimant.
        let remote = table.values
            .filter {
                $0.playing
                    && $0.effectiveBundleID != chosen
                    && ($0.effectiveBundleID).map(claimsPlaying) ?? false
                    && ($0.effectiveBundleID).map {
                        AudioActivityMonitor.isOutputting(
                            player: $0, audioBundles: audio)
                    } ?? false
            }
            .max { $0.receivedHost < $1.receivedHost }
        guard let b = remote?.effectiveBundleID else {
            return Arbitration(bundle: chosen, mode: .normal)
        }
        return Arbitration(bundle: b, mode: .connectRemote(from: chosen))
    }
}
