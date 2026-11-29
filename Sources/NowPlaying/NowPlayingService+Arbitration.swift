import Foundation

/// Which bundle should drive the clock, and in which mode (normal vs the
/// sticky Connect-remote session — see PlayerArbitrator for the rules).
@MainActor
extension NowPlayingService {

    /// The bundle the MR/AS layer would choose without Connect logic:
    /// MR now-playing while the adapter is healthy; first running supported
    /// player when the adapter is restarting/unavailable.
    private func normalChoice() -> String? {
        switch adapterHealth {
        case .running, .starting:
            return mrNowPlaying
        case .restarting, .unavailable:
            return AppleScriptBridge.supportedPlayers.first {
                bridge.isPlayerRunning($0)
            }
        }
    }

    /// Re-runs the arbitrator and applies the result; owns the silence
    /// streaks it consumes (claimant debounce for entry, remote linger
    /// for exit).
    func recomputeArbitration(now: Double) {
        let normal = normalChoice()
        // Debounce streak for the claimant's silence.
        if let n = normal,
           !AudioActivityMonitor.isOutputting(player: n,
                                              audioBundles: audioOutputting) {
            if notOutputtingSince == nil || notOutputtingBundle != n {
                notOutputtingSince = now
                notOutputtingBundle = n
            }
        } else {
            notOutputtingSince = nil
            notOutputtingBundle = nil
        }
        // Remote-silence streak (linger exit) — tracked against the remote
        // bundle of the *previous* arbitration.
        if case .connectRemote = arbitrationMode, let b = activeBundleID,
           !AudioActivityMonitor.isOutputting(
               player: b, audioBundles: audioOutputting) {
            if remoteSilentSince == nil { remoteSilentSince = now }
        } else {
            remoteSilentSince = nil
        }
        let arb = arbitrator.arbitrate(
            mrNowPlaying: normal,
            claimsPlaying: { [self] b in claimsPlaying(b) },
            audio: audioOutputting,
            table: mrTable,
            notOutputtingSince: notOutputtingSince,
            remoteSilentSince: remoteSilentSince,
            processAlive: { [self] b in bridge.isPlayerRunning(b) },
            previous: Arbitration(bundle: activeBundleID,
                                  mode: arbitrationMode),
            now: now)
        if arb.bundle != activeBundleID {
            pendingDiscontinuity = true   // player switch = hard rebase
            if case .connectRemote = arb.mode {
                remoteRefreshDue = true
                lastRemoteAnchorKey = nil
                remoteSanitizer.reset()
            }
        }
        arbitrationMode = arb.mode
        activeBundleID = arb.bundle
    }

    /// Best-known playing state: AS for Spotify/Music (its claim decides),
    /// the MR table otherwise.
    private func claimsPlaying(_ b: String) -> Bool {
        if AppleScriptBridge.supportedPlayers.contains(b) {
            return b == lastASBundle ? lastASPlaying
                                     : (mrTable[b]?.playing ?? false)
        }
        return mrTable[b]?.playing ?? false
    }
}
