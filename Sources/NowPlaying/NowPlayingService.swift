import Foundation
import Observation
import LyricsKit

/// Fuses the MediaRemote adapter (events/metadata/MR anchors) with
/// AppleScript position polling (authoritative for Spotify/Music, per spike
/// findings that MR anchors carry per-anchor bias of −2.1 s…+0.2 s).
@Observable
@MainActor
public final class NowPlayingService {

    public enum PositionSource: String, Sendable {
        case appleScript, mediaRemote, none
    }

    public struct Diagnostics: Sendable {
        public var lastSampleErrorMs: Double?
        public var lastASRTTMs: Double?       // IPC round trip (send→receive)
        public var lastAeRTTMs: Double?       // Apple-Event RTT inside the helper
        public var lastMidBiasMs: Double?     // removed bias: proc-mid − in-script-mid
        public var lastASArtist: String?
        public var lastMRArtist: String?
        public var mrAnchorAgeMs: Double?
        public var mrMinusASMs: Double?
        public var adapterRestartCount = 0
        public var activePlayerName: String?

        public init() {}
    }

    public private(set) var track: TrackRef?
    public private(set) var clock = PlaybackClock()
    public private(set) var positionSource: PositionSource = .none
    public private(set) var adapterHealth: AdapterProcess.Health = .starting
    public private(set) var playing = false
    public private(set) var trackGeneration = 0
    public private(set) var diagnostics = Diagnostics()
    /// Session-only position nudge from the HUD (±50 ms buttons).
    public var diagnosticOffsetMs: Double = 0
    /// Fired on every trackGeneration bump — the App wires lyrics fetch here
    /// so fetches are not view-driven (work with the window closed).
    public var onTrackChange: (@MainActor (TrackRef?, Int) -> Void)?

    public var position: Double {
        clock.position(atHost: HostClock.now())
            + diagnosticOffsetMs / 1000
    }

    private let bridge = AppleScriptBridge()
    private let adapter: AdapterProcess?
    private var merger = PayloadMerger()
    private var sanitizer = AnchorSanitizer()
    private var snapshot: MRSnapshot?
    private var pollTask: Task<Void, Never>?
    private var eventTask: Task<Void, Never>?
    private var activeBundleID: String?
    private var lastASPollHost = 0.0
    private var asPollDue = true
    private var pendingDiscontinuity = false
    private var lastTrackKey: String?

    public init(adapterPaths: AdapterPaths?) {
        adapter = AdapterProcess(paths: adapterPaths)
    }

    // MARK: - Lifecycle

    public func start() {
        guard pollTask == nil else { return }
        if let adapter {
            eventTask = Task { [weak self] in
                guard let events = await self?.adapter?.events else { return }
                for await ev in events {
                    await self?.handle(event: ev)
                }
            }
            Task { await adapter.start() }
        }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    public func stop() {
        pollTask?.cancel()
        eventTask?.cancel()
        pollTask = nil
        eventTask = nil
        if let adapter { Task { await adapter.stop() } }
    }

    /// Synchronous teardown — safe from applicationWillTerminate / signal
    /// handlers where async work would be dropped.
    public nonisolated func shutdownNow() {
        bridge.terminateNow()
        adapter?.terminateNow()
    }

    // MARK: - Adapter events

    private func handle(event: AdapterProcess.Event) async {
        switch event {
        case .health(let h):
            adapterHealth = h
            if case .restarting(let n, _) = h { diagnostics.adapterRestartCount = n }
        case .line(let data):
            let host = HostClock.now()
            if merger.feed(line: data) != nil {
                let snap = MRSnapshot(state: merger.state, receivedHost: host)
                snapshot = snap
                handleMRSnapshot(snap)
            }
        }
    }

    private func handleMRSnapshot(_ snap: MRSnapshot) {
        let bundle = snap.effectiveBundleID
        var switchedToMRPlayer = false
        if let bundle, bundle != activeBundleID {
            switchedToMRPlayer =
                !AppleScriptBridge.supportedPlayers.contains(bundle)
            activeBundleID = bundle
        }
        // Metadata refresh via MR for non-AS players only — for Spotify/Music
        // the AS sample in applyASSample is the single identity source.
        if let bundle, let title = snap.title,
           !AppleScriptBridge.supportedPlayers.contains(bundle) {
            updateTrack(bundleID: bundle, title: title,
                        artist: snap.artist, album: snap.album,
                        durationMs: snap.durationMs)
        }
        // Position path: gate on the emitting bundle, not positionSource —
        // the first anchor of a newly active non-AS player must not be
        // dropped while positionSource still reads .appleScript. On a switch
        // the anchor is a discontinuity (fresh player, fresh position).
        if let bundle,
           !AppleScriptBridge.supportedPlayers.contains(bundle),
           let sample = sanitizer.evaluate(snap) {
            var s = sample
            s.isDiscontinuity = switchedToMRPlayer || consumeDiscontinuity()
            applySample(s)
        }
        // Any MR event for an AS-driven player triggers an immediate AS poll.
        if bundle == activeBundleID,
           AppleScriptBridge.supportedPlayers.contains(bundle ?? "") {
            asPollDue = true
        }
    }

    // MARK: - Poll loop

    private func tick() async {
        let now = HostClock.now()
        updateActivePlayer()
        guard let bundle = activeBundleID else {
            positionSource = .none
            playing = false
            return
        }

        if AppleScriptBridge.supportedPlayers.contains(bundle) {
            positionSource = .appleScript
            let interval = playing ? 0.25 : 1.0
            if asPollDue || now - lastASPollHost >= interval {
                asPollDue = false
                lastASPollHost = now
                if let s = await bridge.sample(bundleID: bundle) {
                    applyASSample(s, bundle: bundle)
                }
            }
        } else {
            positionSource = .mediaRemote
            playing = snapshot?.playing ?? playing
        }
    }

    private func updateActivePlayer() {
        // MR wins while the adapter is healthy; otherwise the first running
        // supported player (never send AS to a player that isn't running).
        // A restarting adapter is unhealthy for selection: without this the
        // AS fallback never engages while restart attempts churn.
        switch adapterHealth {
        case .running, .starting:
            if activeBundleID == nil,
               let b = snapshot?.effectiveBundleID {
                activeBundleID = b
            }
        case .restarting, .unavailable:
            if activeBundleID == nil || !isActivePlayerRunning {
                for b in AppleScriptBridge.supportedPlayers
                where bridge.isPlayerRunning(b) {
                    activeBundleID = b
                    break
                }
            }
        }
    }

    private var isActivePlayerRunning: Bool {
        guard let activeBundleID else { return false }
        if AppleScriptBridge.supportedPlayers.contains(activeBundleID) {
            return bridge.isPlayerRunning(activeBundleID)
        }
        return true   // non-AS players: trust MR
    }

    private func applyASSample(_ s: ASSample, bundle: String) {
        diagnostics.lastASRTTMs = s.rtt * 1000
        diagnostics.lastAeRTTMs = s.aeRTT * 1000
        diagnostics.lastMidBiasMs = s.midBias * 1000
        playing = s.playing
        // AS is the authoritative source for Spotify/Music — including track
        // identity: MR emits ~1 s late and skips emits entirely on
        // same-track restarts, so AS must drive change detection here.
        // (Spec's "MR when healthy" metadata preference is narrowed to
        // non-AS players; MR emits merge into the same TrackRef via key.)
        diagnostics.lastASArtist = s.artist
        diagnostics.lastMRArtist =
            snapshot?.effectiveBundleID == bundle ? snapshot?.artist : nil
        if let title = s.title {
            updateTrack(bundleID: bundle, title: title,
                        artist: mergedArtist(as: s.artist, asTitle: title,
                                             bundle: bundle),
                        album: s.album, durationMs: s.durationMs)
        }
        // Diagnostic: MR extrapolated position vs AS truth.
        if let snap = snapshot, let mp = snap.position(atHost: s.host) {
            diagnostics.mrMinusASMs = (mp - s.position) * 1000
            if let ah = snap.anchorHost {
                diagnostics.mrAnchorAgeMs = (s.host - ah) * 1000
            }
        }
        var sample = ClockSample(position: s.position, host: s.host,
                                 rate: s.playing ? 1.0 : 0.0,
                                 playing: s.playing)
        sample.isDiscontinuity = consumeDiscontinuity()
        applySample(sample)
    }

    private func applySample(_ s: ClockSample) {
        diagnostics.lastSampleErrorMs =
            clock.predictedError(of: s) * 1000
        clock.apply(sample: s)
    }

    private func consumeDiscontinuity() -> Bool {
        defer { pendingDiscontinuity = false }
        return pendingDiscontinuity
    }

    private func updateTrack(bundleID: String, title: String,
                             artist: String?, album: String?,
                             durationMs: Int?) {
        let ref = TrackRef(playerBundleID: bundleID, title: title,
                           artist: artist ?? "", album: album,
                           durationMs: durationMs)
        // Same identity as current track → merge fields, don't bump generation.
        if var existing = track,
           existing.key == ref.key
            || (ref.durationMs == nil && ref.looseKey == existing.looseKey) {
            if ref.durationMs != nil { existing.durationMs = ref.durationMs }
            existing.album = ref.album ?? existing.album
            track = existing
            return
        }
        if ref.key != lastTrackKey {
            lastTrackKey = ref.key
            track = ref
            trackGeneration += 1
            pendingDiscontinuity = true
            sanitizer.reset()
            onTrackChange?(ref, trackGeneration)
        }
    }

    /// Union of AS and MR artist names when both describe the same song.
    /// Spotify's AS `artist` reports only the primary artist ("Lil Peep"),
    /// which can't tiebreak same-title multi-artist releases (nuts: lil skil
    /// vs rainy bear versions). MR carries the full artist line.
    private func mergedArtist(as asArtist: String?, asTitle: String,
                              bundle: String) -> String? {
        let snap = snapshot?.effectiveBundleID == bundle ? snapshot : nil
        return Self.mergeArtists(asArtist: asArtist, asTitle: asTitle,
                                 mrArtist: snap?.artist, mrTitle: snap?.title)
    }

    nonisolated static func mergeArtists(asArtist: String?, asTitle: String,
                             mrArtist: String?, mrTitle: String?) -> String? {
        guard let asArtist, !asArtist.isEmpty else { return mrArtist ?? asArtist }
        guard let mrTitle, let mrArtist,
              normalizedTitle(mrTitle) == normalizedTitle(asTitle)
        else { return asArtist }
        var seen = Set<String>()
        var parts: [String] = []
        for a in splitArtists(asArtist) + splitArtists(mrArtist)
        where seen.insert(normalizedTitle(a)).inserted {
            parts.append(a)
        }
        return parts.isEmpty ? asArtist : parts.joined(separator: ", ")
    }

    nonisolated private static let artistSeparators = CharacterSet(
        charactersIn: ",&/、;")

    nonisolated private static let featSplitter = try! NSRegularExpression(
        pattern: "\\s+(?:feat\\.?|ft\\.?|x)\\s+", options: [.caseInsensitive])

    nonisolated static func splitArtists(_ s: String) -> [String] {
        s.components(separatedBy: artistSeparators)
            .flatMap { part in
                featSplitter.stringByReplacingMatches(
                    in: part, range: NSRange(part.startIndex..., in: part),
                    withTemplate: "|").components(separatedBy: "|")
            }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    nonisolated static func normalizedTitle(_ s: String) -> String {
        let lowered = s.lowercased()
        let stripped = lowered.components(
            separatedBy: .alphanumerics.inverted).joined()
        return stripped.isEmpty ? lowered : stripped
    }
}
