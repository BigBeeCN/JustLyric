import Foundation

/// One-shot `mediaremote-adapter.pl … get --bundle-id=B --micros
/// --no-artwork`: returns the app's own now-playing entry even while a
/// different app holds the shared now-playing slot — needed to keep a
/// Spotify Connect web player's anchors fresh while the desktop client
/// claims now-playing. Off-main, self-terminating; the caller serializes
/// calls (never more than one in flight).
public enum AdapterGet {

    /// Sendability wrapper: dicts are built once and never mutated.
    public struct Entries: @unchecked Sendable {
        public var dicts: [[String: Any]]
    }

    /// Run `get` for `bundleID`; returns raw payload dicts (empty on
    /// failure/no match). The adapter prints a JSON array for --bundle-id.
    /// `includeArtwork` drops `--no-artwork` (used by ArtworkService —
    /// artworkData arrives as base64).
    public static func entries(bundleID: String,
                               paths: AdapterPaths,
                               includeArtwork: Bool = false) async -> Entries {
        await withCheckedContinuation { cont in
            DispatchQueue.global().async {
                cont.resume(returning: Entries(
                    dicts: run(bundleID: bundleID, paths: paths,
                               includeArtwork: includeArtwork)))
            }
        }
    }

    private static func run(bundleID: String,
                            paths: AdapterPaths,
                            includeArtwork: Bool) -> [[String: Any]] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        var args = [paths.script, paths.framework, paths.testClient,
                    "get", "--micros"]
        if !includeArtwork { args.append("--no-artwork") }
        args.append("--bundle-id=\(bundleID)")
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0,
              let list = try? JSONSerialization.jsonObject(with: data)
                    as? [[String: Any]] else { return [] }
        return list
    }
}
