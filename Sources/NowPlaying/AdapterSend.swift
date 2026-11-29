import Foundation

/// One-shot `mediaremote-adapter.pl … send <MRCommandID>` — the command
/// goes to whatever app MediaRemote currently registers as now-playing.
/// Fire-and-forget: spawn off-main, no output, self-terminating.
public enum AdapterSend {

    /// MRCommand IDs (MediaRemote.h / adapter usage text).
    public static let togglePlayPause = 2   // kMRTogglePlayPause
    public static let nextTrack = 4         // kMRNextTrack
    public static let previousTrack = 5     // kMRPreviousTrack

    public static func send(command id: Int, paths: AdapterPaths?) {
        spawn(paths: paths, args: ["send", "\(id)"])
    }

    /// `mediaremote-adapter.pl … seek <microseconds>` — absolute timeline
    /// position for whatever app MediaRemote registers as now-playing.
    public static func seek(microseconds: Int, paths: AdapterPaths?) {
        spawn(paths: paths, args: ["seek", "\(microseconds)"])
    }

    /// Fire-and-forget one-shot: spawn off-main, no output,
    /// self-terminating.
    private static func spawn(paths: AdapterPaths?, args: [String]) {
        guard let paths, paths.exists else { return }
        DispatchQueue.global().async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            p.arguments = [paths.script, paths.framework, paths.testClient]
                + args
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
        }
    }
}
