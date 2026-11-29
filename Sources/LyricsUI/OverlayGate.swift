import Foundation

/// Unified display gate for the P5 lyric surfaces (ROADMAP P5 明细):
/// a surface shows lyrics iff the user's surface switch is on AND a doc
/// is loaded AND (playing OR the "hide while paused" switch is off).
/// Display-only — never mutates the user's toggles.
public enum OverlayGate {
    public static func shouldShow(surfaceOn: Bool, hasLyrics: Bool,
                                  playing: Bool,
                                  hideWhenPaused: Bool) -> Bool {
        surfaceOn && hasLyrics && (playing || !hideWhenPaused)
    }
}
