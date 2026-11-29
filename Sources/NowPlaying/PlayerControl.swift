import Foundation

/// Transport commands the island's buttons send.
public enum PlayerCommand: String, Sendable, Hashable, CaseIterable {
    case playPause, next, previous
}

/// Which channel a command takes.
public enum PlayerRoute: Sendable, Hashable {
    /// Spotify/Music via the persistent JXA helper (Apple Events).
    case appleScript(String)   // target bundle id
    /// Everything else via the adapter's `send <MRCommandID>` — routed
    /// by MediaRemote to the registered now-playing app.
    case mediaRemote
    /// No active player to command.
    case none
}

/// Pure routing for PlayerControl — tested in PlayerControlTests.
public enum PlayerControlLogic {

    /// Who receives the command: in connectRemote mode the *claimant*
    /// (e.g. Spotify desktop drives the Connect session), otherwise the
    /// active bundle.
    public static func targetBundle(mode: ArbitrationMode,
                                    activeBundleID: String?) -> String? {
        switch mode {
        case .connectRemote(let claimant): return claimant
        case .normal: return activeBundleID
        }
    }

    public static func route(mode: ArbitrationMode,
                             activeBundleID: String?) -> PlayerRoute {
        guard let b = targetBundle(mode: mode,
                                   activeBundleID: activeBundleID)
        else { return .none }
        return AppleScriptBridge.supportedPlayers.contains(b)
            ? .appleScript(b) : .mediaRemote
    }

    /// MediaRemote command IDs for the adapter's `send` function.
    public static func mrCommandID(_ cmd: PlayerCommand) -> Int {
        switch cmd {
        case .playPause: return AdapterSend.togglePlayPause
        case .next: return AdapterSend.nextTrack
        case .previous: return AdapterSend.previousTrack
        }
    }

    /// JXA helper verb for `player:verb` commands.
    public static func jxaVerb(_ cmd: PlayerCommand) -> String {
        switch cmd {
        case .playPause: return "playpause"
        case .next: return "next"
        case .previous: return "previous"
        }
    }

    /// Player-side seek target: the per-song lyric offset lives on top
    /// of the player position, so reaching *displayed* ms D means the
    /// player must sit at D − offset.
    public static func seekTargetMs(displayedMs: Double,
                                    offsetMs: Double) -> Double {
        max(0, displayedMs - offsetMs)
    }

    /// JXA `player:seek:<seconds>` verb.
    public static func jxaSeekVerb(targetMs: Double) -> String {
        "seek:\(targetMs / 1000)"
    }

    /// Adapter `seek <microseconds>` argument.
    public static func adapterSeekMicros(targetMs: Double) -> Int {
        Int(targetMs * 1000)
    }

    /// JXA `player:setvolume:<0-100>` verb.
    public static func jxaVolumeVerb(_ v: Int) -> String {
        "setvolume:\(v)"
    }

    /// The volume row only exists for AppleScript players (the JXA
    /// helper reads/writes `sound volume`); other players control their
    /// own volume and MediaRemote exposes none.
    public static func volumeSupported(mode: ArbitrationMode,
                                       activeBundleID: String?) -> Bool {
        guard let b = targetBundle(mode: mode,
                                   activeBundleID: activeBundleID)
        else { return false }
        return AppleScriptBridge.supportedPlayers.contains(b)
    }
}

/// Sends transport commands to the active player. Commands take the
/// same channel the clock reads from (AS for Spotify/Music, MediaRemote
/// for everything else); afterwards an immediate position poll is
/// requested so the lyric clock re-finds the track quickly.
@MainActor
public final class PlayerControl {
    private let service: NowPlayingService

    public init(service: NowPlayingService) {
        self.service = service
    }

    public func send(_ cmd: PlayerCommand) {
        switch PlayerControlLogic.route(mode: service.arbitrationMode,
                                        activeBundleID: service
                                            .activeBundleID) {
        case .appleScript(let bundle):
            let verb = PlayerControlLogic.jxaVerb(cmd)
            let bridge = service.bridge
            Task { _ = await bridge.command(bundleID: bundle,
                                            verb: verb) }
        case .mediaRemote:
            AdapterSend.send(
                command: PlayerControlLogic.mrCommandID(cmd),
                paths: service.adapterPaths)
        case .none:
            break
        }
        service.requestImmediatePoll()
    }

    /// Seek to *displayed* position ms (the coordinate lyric rows and
    /// the progress bar live in) — the track offset is subtracted so the
    /// player lands where the line sits. Spotify/Music via JXA
    /// `playerPosition`, everything else via the adapter's
    /// `seek <microseconds>`; in connectRemote mode the claimant is
    /// driven like the other commands. The next position sample is
    /// flagged a discontinuity so the clock hard-rebases.
    public func seek(toDisplayedMs ms: Double) {
        let target = PlayerControlLogic.seekTargetMs(
            displayedMs: ms, offsetMs: service.trackOffsetMs)
        switch PlayerControlLogic.route(mode: service.arbitrationMode,
                                        activeBundleID: service
                                            .activeBundleID) {
        case .appleScript(let bundle):
            let verb = PlayerControlLogic.jxaSeekVerb(targetMs: target)
            let bridge = service.bridge
            Task { _ = await bridge.command(bundleID: bundle,
                                            verb: verb) }
        case .mediaRemote:
            AdapterSend.seek(
                microseconds: PlayerControlLogic.adapterSeekMicros(
                    targetMs: target),
                paths: service.adapterPaths)
        case .none:
            return
        }
        service.pendingDiscontinuity = true
        service.requestImmediatePoll()
    }

    /// Set the player's `sound volume` (0–100) — AppleScript players
    /// only; no-op for anything else.
    public func setVolume(_ v: Int) {
        guard PlayerControlLogic.volumeSupported(
            mode: service.arbitrationMode,
            activeBundleID: service.activeBundleID),
              let b = PlayerControlLogic.targetBundle(
                mode: service.arbitrationMode,
                activeBundleID: service.activeBundleID)
        else { return }
        let verb = PlayerControlLogic.jxaVolumeVerb(
            min(100, max(0, v)))
        let bridge = service.bridge
        Task { _ = await bridge.command(bundleID: b, verb: verb) }
    }
}
