import SwiftUI

/// P3c-3 measurement gates: env vars switch each main-window cost
/// center off so one build covers the whole experiment battery.
public enum ExpFlags {
    static let noPlusLighter =
        ProcessInfo.processInfo.environment["JL_NO_PL"] == "1"
    static let noBlur =
        ProcessInfo.processInfo.environment["JL_NO_BLUR"] == "1"
    static let timelineUncapped =
        ProcessInfo.processInfo.environment["JL_TL_UNCAP"] == "1"
    public static let noAmbient =
        ProcessInfo.processInfo.environment["JL_NO_AMBIENT"] == "1"
}
