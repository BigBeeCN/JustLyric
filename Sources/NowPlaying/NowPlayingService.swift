import Foundation
import Observation
import LyricsKit

/// Fuses the MediaRemote adapter (events/metadata/MR anchors) with
/// AppleScript position polling (authoritative for Spotify/Music, per spike
/// findings that MR anchors carry per-anchor bias of −2.1 s…+0.2 s), and
/// CoreAudio output arbitration for Spotify Connect: the desktop client
/// claims now-playing + AS `playing` while the web player (e.g. Chrome)
/// produces the audio — that case is remote mode, where the remote app's
/// own `get --bundle-id` anchors drive the clock.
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

    public internal(set) var track: TrackRef?
    public private(set) var clock = PlaybackClock()
    public private(set) var positionSource: PositionSource = .none
    public private(set) var adapterHealth: AdapterProcess.Health = .starting
    public internal(set) var playing = false
    public internal(set) var trackGeneration = 0
    public internal(set) var diagnostics = Diagnostics()
    /// .normal or .connectRemote — see PlayerArbitrator.
    public internal(set) var arbitrationMode: ArbitrationMode = .normal
    /// Bundle IDs with a running CoreAudio output (1 Hz probe).
    public private(set) var audioOutputting: Set<String> = []
    /// Track artwork (Spotify URL fetch / adapter get for others).
    public let artwork = ArtworkService()
    /// Per-song lyric timing offset (ms) — persisted via track_offsets,
    /// mirrored here by LyricsSession and applied to `position`.
    public var trackOffsetMs: Double = 0
    /// The target player's `sound volume` (0–100) — refreshed with each
    /// AppleScript sample; nil for non-AS players.
    public internal(set) var volume: Int?
    /// Fired on every trackGeneration bump — the App wires lyrics fetch here
    /// so fetches are not view-driven (work with the window closed).
    public var onTrackChange: (@MainActor (TrackRef?, Int) -> Void)?

    public var position: Double {
        clock.position(atHost: HostClock.now())
            + trackOffsetMs / 1000
    }

    let bridge = AppleScriptBridge()
    private let adapter: AdapterProcess?
    let adapterPaths: AdapterPaths?
    private let audioMonitor = AudioActivityMonitor()
    let arbitrator = PlayerArbitrator()
    private var merger = PayloadMerger()
    var sanitizer = AnchorSanitizer()      // stream-anchored path
    var remoteSanitizer = AnchorSanitizer()  // connectRemote get anchors
    var snapshot: MRSnapshot?              // last stream emit (diagnostics)
    var mrTable: [String: MRSnapshot] = [:]  // latest snapshot per bundle
    var mrNowPlaying: String?             // bundle MR currently reports
    /// The bundle the clock follows — exposed for UI (volume row shows
    /// only for AppleScript players).
    public internal(set) var activeBundleID: String?
    private var pollTask: Task<Void, Never>?
    private var eventTask: Task<Void, Never>?
    private var lastASPollHost = 0.0
    private var lastAudioProbeHost = 0.0
    private var asPollDue = true
    var pendingDiscontinuity = false
    var lastTrackKey: String?
    // Arbitration state
    var notOutputtingSince: Double?
    var notOutputtingBundle: String?
    var remoteSilentSince: Double?        // remote session: B silent since
    var lastASBundle: String?
    var lastASPlaying = false
    var lastASTrackID: String?
    // Remote-refresh state (get --bundle-id, at most one in flight)
    var getInFlight = false
    var remoteRefreshDue = false
    var lastRemoteRefreshHost = 0.0
    var lastRemoteAnchorKey: String?
    var discoveryAttempts: [String: Double] = [:]

    public init(adapterPaths: AdapterPaths?) {
        self.adapterPaths = adapterPaths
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
            recomputeArbitration(now: HostClock.now())
        case .line(let data):
            let host = HostClock.now()
            if merger.feed(line: data) != nil {
                let snap = MRSnapshot(state: merger.state, receivedHost: host)
                handleMRSnapshot(snap)
            }
        }
    }

    private func handleMRSnapshot(_ snap: MRSnapshot) {
        guard let bundle = snap.effectiveBundleID else { return }
        snapshot = snap
        mrTable[bundle] = snap
        mrNowPlaying = bundle
        let wasActive = activeBundleID
        recomputeArbitration(now: snap.receivedHost)
        // A claimant emit while remote-active is a change trigger for B.
        if case .connectRemote(let from) = arbitrationMode, bundle == from {
            remoteRefreshDue = true
        }
        // While remote-active, the remote's own emits still arrive (e.g. at
        // track changes) — feed them straight into the remote anchor path.
        if case .connectRemote = arbitrationMode, bundle == activeBundleID {
            feedRemoteSnapshot(snap, bundle: bundle)
            return
        }
        // MR event for an AS-driven player ⇒ immediate AS poll.
        if bundle == activeBundleID,
           AppleScriptBridge.supportedPlayers.contains(bundle) {
            asPollDue = true
            return
        }
        // Metadata + stream anchors only for the ACTIVE non-AS bundle in
        // normal mode (AS players take the AS path; emits of a claimant that
        // lost arbitration only populate the table).
        guard bundle == activeBundleID, arbitrationMode == .normal,
              !AppleScriptBridge.supportedPlayers.contains(bundle)
        else { return }
        if let title = snap.title {
            updateTrack(bundleID: bundle, title: title,
                        artist: snap.artist, album: snap.album,
                        durationMs: snap.durationMs)
        }
        if var s = sanitizer.evaluate(snap) {
            s.isDiscontinuity =
                (wasActive != bundle) || consumeDiscontinuity()
            applySample(s)
        }
    }

    // MARK: - Poll loop

    private func tick() async {
        let now = HostClock.now()
        if now - lastAudioProbeHost >= 1.0 {
            lastAudioProbeHost = now
            // HAL mach_msg round-trips take ~10–40 ms — keep them off the
            // main actor (measured: per-second frame hitches).
            let monitor = audioMonitor
            let bundles = await Task.detached {
                monitor.outputtingBundles() }.value
            audioOutputting = bundles
            discoverAudioPlayers(now: now)
        }
        recomputeArbitration(now: now)
        guard let bundle = activeBundleID else {
            positionSource = .none
            playing = false
            return
        }

        switch arbitrationMode {
        case .connectRemote(let claimed):
            positionSource = .mediaRemote
            // Claimant is polled at 4 Hz as a *trigger* only — its mirrored
            // position must never reach the clock.
            if AppleScriptBridge.supportedPlayers.contains(claimed),
               now - lastASPollHost >= 0.25 {
                lastASPollHost = now
                if let s = await bridge.sample(bundleID: claimed) {
                    handleTriggerSample(s, bundle: claimed)
                }
            }
            if remoteRefreshDue || now - lastRemoteRefreshHost >= 5.0 {
                requestGet(bundle: bundle, remoteRefresh: true)
            }
            playing = mrTable[bundle]?.playing ?? playing
        case .normal:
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
                playing = mrTable[bundle]?.playing ?? playing
            }
        }
    }

    // MARK: - Samples

    func applySample(_ s: ClockSample) {
        diagnostics.lastSampleErrorMs =
            clock.predictedError(of: s) * 1000
        clock.apply(sample: s)
    }

    func consumeDiscontinuity() -> Bool {
        defer { pendingDiscontinuity = false }
        return pendingDiscontinuity
    }

    /// Force the next tick to poll immediately — called after transport
    /// commands so the clock re-finds the track/state without waiting
    /// out the poll interval. Covers both the normal AS path and the
    /// connectRemote claimant-trigger + remote-refresh paths.
    func requestImmediatePoll() {
        asPollDue = true
        remoteRefreshDue = true
        lastASPollHost = 0
    }
}
