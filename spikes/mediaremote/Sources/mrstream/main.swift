import Foundation

// mrstream — Spike A consumer for mediaremote-adapter.
// Subcommands:
//   observe                  1/s summary line (title, pos extrapolated, ...)
//   bench --seconds N [--csv path] [--no-micros]
//                            compare extrapolated + naive position vs
//                            Spotify AppleScript `player position`, print stats
//                            (default: --micros stream, per-anchor stats;
//                             --no-micros = legacy whole-second timestamps)
//   poll --seconds N         1/s AS position vs micros-extrapolated position
//                            (for the backgrounded-player test)
//   events                   log every stream update with wall+mono timestamps

let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let script = dir.appendingPathComponent("vendor/bin/mediaremote-adapter.pl").path
let framework = dir.appendingPathComponent("vendor/build/MediaRemoteAdapter.framework").path

var args = Array(CommandLine.arguments.dropFirst())
let cmd = args.isEmpty ? "observe" : args.removeFirst()

setvbuf(stdout, nil, _IONBF, 0)  // spike tool: unbuffered prints

let micros = !args.contains("--no-micros")
args.removeAll { $0 == "--no-micros" }
let noDiff = args.contains("--no-diff")
args.removeAll { $0 == "--no-diff" }

func opt(_ name: String) -> String? {
    if let i = args.firstIndex(of: "--\(name)"), i + 1 < args.count { return args[i + 1] }
    return args.first(where: { $0.hasPrefix("--\(name)=") })?.components(separatedBy: "=").last
}

var streamArgs = ["--no-artwork"]
if micros { streamArgs.append("--micros") }
if noDiff { streamArgs.append("--no-diff") }
let reader = StreamReader(script: script, framework: framework, args: streamArgs)
if let pl = opt("payload-log") { reader.payloadLogPath = pl }
let t0 = ContinuousClock.now
let df = ISO8601DateFormatter()
df.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

func mono() -> Double {
    let c = t0.duration(to: ContinuousClock.now).components
    return Double(c.seconds) + Double(c.attoseconds) / 1e18
}

switch cmd {
case "observe":
    print("stream args: \(streamArgs)")
    try reader.start { _, _ in }
    while true {
        let s = reader.state
        let now = Date()
        let pos = s.computedPosition(at: now)
        let posMicros = s.computedPositionMicros(at: now)
        print(String(format: "[%@] %@ — %@ | %@ | playing=%@ rate=%.2f elapsed=%@/%@us ts=%@/%@ dur=%@ art=%dB comp=%@ compMicros=%@",
                     df.string(from: now),
                     s.title ?? "?", s.artist ?? "?",
                     s.bundleIdentifier ?? "?",
                     String(s.playing), s.playbackRate,
                     s.elapsedTime.map { String(format: "%.3f", $0) } ?? "nil",
                     s.elapsedTimeMicros.map { String($0) } ?? "nil",
                     s.timestamp.map { df.string(from: $0) } ?? "nil",
                     s.timestampEpochMicros.map { String($0) } ?? "nil",
                     (s.durationMicros.map { String(format: "%.1f", Double($0) / 1e6) }
                        ?? s.duration.map { String(format: "%.1f", $0) }) ?? "nil",
                     s.artworkBytes,
                     pos.map { String(format: "%.3f", $0) } ?? "nil",
                     posMicros.map { String(format: "%.3f", $0) } ?? "nil"))
        fflush(stdout)
        Thread.sleep(forTimeInterval: 1.0)
    }

case "events":
    print("stream args: \(streamArgs)")
    try reader.start { isDiff, keys in
        let s = reader.state
        print(String(format: "[%@] mono=%9.3f diff=%@ keys=%@ | playing=%@ elapsed=%@ title=%@",
                     df.string(from: Date()), mono(), String(isDiff),
                     keys.joined(separator: ","),
                     String(s.playing),
                     (s.elapsedTimeMicros.map { String(format: "%.3f", Double($0) / 1e6) }
                        ?? s.elapsedTime.map { String(format: "%.3f", $0) }) ?? "nil",
                     s.title ?? "?"))
        fflush(stdout)
    }
    reader.waitExit()

case "bench":
    let secs = Int(opt("seconds") ?? "120") ?? 120
    print("stream args: \(streamArgs) micros=\(micros)")
    try reader.start { _, _ in }
    Bench.run(reader: reader, seconds: secs, csvPath: opt("csv"), micros: micros)

case "poll":
    let secs = Int(opt("seconds") ?? "20") ?? 20
    try reader.start { _, _ in }
    Bench.poll(reader: reader, seconds: secs)

default:
    fputs("unknown subcommand \(cmd)\n", stderr)
    exit(2)
}
