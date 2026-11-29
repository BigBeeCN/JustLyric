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
}
