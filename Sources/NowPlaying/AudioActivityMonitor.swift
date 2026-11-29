import CoreAudio
import Foundation

/// Which apps are *actually* playing audio, per CoreAudio process objects.
/// Spotify Connect makes the desktop client claim MR now-playing (and AS
/// `playing`) while the audio comes from e.g. the Chrome web player — MR/AS
/// alone cannot tell the difference, `IsRunningOutput` can. Polled at most
/// 1×/s from the service tick; some processes output constantly
/// (WebKit.GPU, hyperConnect), so output is a veto signal, not a selector.
public struct AudioActivityMonitor: Sendable {

    public init() {}

    /// Bundle IDs of every audio process with a running output stream.
    public func outputtingBundles() -> Set<String> {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &addr, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        var ids = [AudioObjectID](
            repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &addr, 0, nil, &size, &ids) == noErr
        else { return [] }
        var out = Set<String>()
        for id in ids where isRunningOutput(id) {
            if let bundle = bundleID(of: id) { out.insert(bundle) }
        }
        return out
    }

    private func isRunningOutput(_ obj: AudioObjectID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, &running) == noErr
            && running != 0
    }

    private func bundleID(of obj: AudioObjectID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var cf: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, &cf) == noErr,
              let s = cf?.takeRetainedValue() else { return nil }
        return s as String
    }

    // MARK: - pure mapping helpers

    /// True when any outputting bundle belongs to `player`: exact match, a
    /// `.helper*` suffix (com.google.Chrome.helper, com.microsoft.edgemac.helper),
    /// or Safari's com.apple.WebKit.GPU renderer.
    public static func isOutputting(player: String,
                                    audioBundles: Set<String>) -> Bool {
        for b in audioBundles {
            if b == player || b.hasPrefix(player + ".") { return true }
            if player == "com.apple.Safari", b == "com.apple.WebKit.GPU" {
                return true
            }
        }
        return false
    }

    /// The player owning an audio-process bundle, when the mapping is known:
    /// a trailing `.helper` / `.helper.*` component ⇒ the app prefix
    /// (com.google.Chrome.helper → com.google.Chrome); com.apple.WebKit.GPU
    /// ⇒ com.apple.Safari. Other bundles return nil — their output does not
    /// identify a media player.
    public static func parentPlayer(forAudioBundle b: String) -> String? {
        if b == "com.apple.WebKit.GPU" { return "com.apple.Safari" }
        guard let r = b.range(of: ".helper", options: .backwards),
              r.upperBound == b.endIndex
                || b[r.upperBound...].hasPrefix(".")
        else { return nil }
        return String(b[..<r.lowerBound])
    }
}
