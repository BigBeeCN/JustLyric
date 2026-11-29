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
}
