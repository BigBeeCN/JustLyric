import Testing
import Foundation
@testable import NowPlaying

/// Transport-command routing: AppleScript players get JXA helper
/// commands; everything else goes through the adapter's `send`;
/// in connectRemote mode the claimant is commanded (it drives the
/// Connect session).
struct PlayerControlTests {

    private let spotify = "com.spotify.client"
    private let music = "com.apple.Music"
    private let chrome = "com.google.Chrome"

    @Test func normalModeASPlayer() {
        #expect(PlayerControlLogic.route(
            mode: .normal, activeBundleID: spotify)
            == .appleScript(spotify))
        #expect(PlayerControlLogic.route(
            mode: .normal, activeBundleID: music)
            == .appleScript(music))
    }

    @Test func normalModeOtherPlayer() {
        #expect(PlayerControlLogic.route(
            mode: .normal, activeBundleID: chrome) == .mediaRemote)
    }

    @Test func noActivePlayer() {
        #expect(PlayerControlLogic.route(
            mode: .normal, activeBundleID: nil) == .none)
    }

    @Test func connectRemoteCommandsClaimant() {
        // B = the web player producing audio; commands go to C.
        #expect(PlayerControlLogic.route(
            mode: .connectRemote(from: spotify),
            activeBundleID: chrome) == .appleScript(spotify))
    }

    @Test func connectRemoteNonASClaimant() {
        #expect(PlayerControlLogic.route(
            mode: .connectRemote(from: chrome),
            activeBundleID: "com.example.player") == .mediaRemote)
    }

    @Test func mrCommandIDs() {
        #expect(PlayerControlLogic.mrCommandID(.playPause) == 2)
        #expect(PlayerControlLogic.mrCommandID(.next) == 4)
        #expect(PlayerControlLogic.mrCommandID(.previous) == 5)
    }

    @Test func jxaVerbs() {
        #expect(PlayerControlLogic.jxaVerb(.playPause) == "playpause")
        #expect(PlayerControlLogic.jxaVerb(.next) == "next")
        #expect(PlayerControlLogic.jxaVerb(.previous) == "previous")
    }

    // MARK: - Seek

    /// The lyric offset rides on top of the player position, so a seek
    /// to *displayed* time must subtract it from the player target.
    @Test func seekTargetSubtractsOffset() {
        #expect(PlayerControlLogic.seekTargetMs(
            displayedMs: 60_000, offsetMs: 250) == 59_750)
        #expect(PlayerControlLogic.seekTargetMs(
            displayedMs: 60_000, offsetMs: -300) == 60_300)
        // Never negative even with a large positive offset.
        #expect(PlayerControlLogic.seekTargetMs(
            displayedMs: 100, offsetMs: 500) == 0)
    }

    @Test func seekVerbs() {
        #expect(PlayerControlLogic.jxaSeekVerb(targetMs: 12_500)
            == "seek:12.5")
        #expect(PlayerControlLogic.adapterSeekMicros(targetMs: 12_500)
            == 12_500_000)
    }

    /// Seek routes through the same channel table as transport —
    /// claimant in connectRemote, AS for Spotify/Music, adapter else.
    @Test func seekRouting() {
        #expect(PlayerControlLogic.route(
            mode: .connectRemote(from: spotify),
            activeBundleID: chrome) == .appleScript(spotify))
        #expect(PlayerControlLogic.route(
            mode: .normal, activeBundleID: chrome) == .mediaRemote)
    }

    // MARK: - Volume

    @Test func volumeSupportedOnlyForASPlayers() {
        #expect(PlayerControlLogic.volumeSupported(
            mode: .normal, activeBundleID: spotify))
        #expect(PlayerControlLogic.volumeSupported(
            mode: .normal, activeBundleID: music))
        #expect(!PlayerControlLogic.volumeSupported(
            mode: .normal, activeBundleID: chrome))
        #expect(!PlayerControlLogic.volumeSupported(
            mode: .normal, activeBundleID: nil))
        // Remote mode: the claimant decides.
        #expect(PlayerControlLogic.volumeSupported(
            mode: .connectRemote(from: spotify), activeBundleID: chrome))
        #expect(!PlayerControlLogic.volumeSupported(
            mode: .connectRemote(from: chrome),
            activeBundleID: spotify))
    }

    @Test func volumeVerb() {
        #expect(PlayerControlLogic.jxaVolumeVerb(75) == "setvolume:75")
    }
}
