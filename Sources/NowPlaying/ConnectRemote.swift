import Foundation
import LyricsKit

/// connectRemote mode: the claimant (e.g. Spotify desktop) mirrors a remote
/// Connect session — its AS state is only a *trigger*, never a position
/// source. The real device's own `get --bundle-id` entry carries current
/// title and an (elapsed, timestamp) anchor, so it is refreshed:
///   - on every MR emit from the claimant
///   - on every AS state/track change of the claimant
///   - every 5 s while remote-active
/// and fed through a dedicated AnchorSanitizer (identical anchors deduped).
@MainActor
extension NowPlayingService {

    /// Outputting audio bundles whose parent player is missing from the MR
    /// table (JL started after a takeover — the remote never emitted on our
    /// stream): fetch its entry once, retry at most every 10 s.
    func discoverAudioPlayers(now: Double) {
        for ab in audioOutputting {
            guard let parent = AudioActivityMonitor.parentPlayer(
                    forAudioBundle: ab),
                  mrTable[parent] == nil,
                  now - (discoveryAttempts[parent] ?? 0) >= 10
            else { continue }
            // Record the attempt only when the get actually launches —
            // otherwise a sibling's in-flight get would consume it and the
            // missing player would wait out the full retry interval.
            if requestGet(bundle: parent) {
                discoveryAttempts[parent] = now
            }
        }
    }

    /// One `get` in flight at a time; results land back on the main actor.
    /// Returns false when skipped (in-flight or no adapter).
    @discardableResult
    func requestGet(bundle: String, remoteRefresh: Bool = false) -> Bool {
        guard !getInFlight, let paths = adapterPaths else { return false }
        getInFlight = true
        if remoteRefresh {
            remoteRefreshDue = false
            lastRemoteRefreshHost = HostClock.now()
        }
        Task { [weak self] in
            let res = await AdapterGet.entries(bundleID: bundle, paths: paths)
            guard let self else { return }
            self.getInFlight = false
            self.ingestGetEntries(res.dicts, requestedBundle: bundle)
        }
        return true
    }

    private func ingestGetEntries(_ dicts: [[String: Any]],
                                  requestedBundle: String) {
        let host = HostClock.now()
        for dict in dicts {
            let snap = MRSnapshot(state: dict, receivedHost: host)
            guard let b = snap.effectiveBundleID else { continue }
            mrTable[b] = snap
            // Entries only drive the clock when they belong to the active
            // remote; other requests just populate the table.
            guard b == requestedBundle, b == activeBundleID,
                  case .connectRemote = arbitrationMode else { continue }
            feedRemoteSnapshot(snap, bundle: b)
        }
    }

    /// A refreshed remote entry drives track identity and the clock.
    /// Identical anchors are deduped — `get` repeats the same pair until
    /// the remote's next change.
    func feedRemoteSnapshot(_ snap: MRSnapshot, bundle: String) {
        if let title = snap.title {
            let gen = trackGeneration
            updateTrack(bundleID: bundle, title: title,
                        artist: snap.artist, album: snap.album,
                        durationMs: snap.durationMs)
            if trackGeneration != gen { remoteSanitizer.reset() }
        }
        let key = "\(snap.elapsedSec ?? -1)|\(snap.timestampEpochSec ?? -1)"
        guard key != lastRemoteAnchorKey else { return }
        lastRemoteAnchorKey = key
        if var s = remoteSanitizer.evaluate(snap) {
            s.isDiscontinuity = consumeDiscontinuity()
            applySample(s)
        }
    }

    /// AS sample on the claimant while remote-active: refreshes the playing
    /// claim + fires refresh triggers on state/track changes. Never applied
    /// to the clock — the mirrored position runs 0.4–1.1 s late.
    func handleTriggerSample(_ s: ASSample, bundle: String) {
        diagnostics.lastASRTTMs = s.rtt * 1000
        diagnostics.lastAeRTTMs = s.aeRTT * 1000
        diagnostics.lastASArtist = s.artist
        let changed = s.playing != lastASPlaying
            || (s.trackID != nil && s.trackID != lastASTrackID)
        lastASBundle = bundle
        lastASPlaying = s.playing
        if let id = s.trackID { lastASTrackID = id }
        if let v = s.volume { volume = v }
        if changed { remoteRefreshDue = true }
    }
}
