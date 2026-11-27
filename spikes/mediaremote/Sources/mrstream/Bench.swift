import Foundation

struct Sample {
    let tRel: Double     // seconds since bench start
    let t: Date          // sample instant (midpoint of AppleScript call)
    let asPos: Double    // Spotify AppleScript `player position` (s)
    let extrap: Double?  // computedPosition(-Micros) at t
    let naive: Double?   // raw elapsedTime (stale)
    let anchorID: Int64  // timestampEpochMicros identifying the anchor
    let anchorAge: Double  // t - anchorReceivedAt (s)
    let rtt: Double      // AppleScript round-trip (s)
}

enum Bench {
    /// Serial queue required: NSAppleScript is not thread-safe.
    private static let asQueue = DispatchQueue(label: "applescript.serial")

    private static let positionScript: NSAppleScript? = {
        // Avoid reserved words (st/result). Compile once, run on one queue.
        NSAppleScript(source: #"tell application "Spotify" to get player position"#)
    }()

    /// Returns (position, t0, t1, rtt). Must be called on asQueue.
    private static func querySpotifyPosition() -> (Double, Date, Date, Double)? {
        var err: NSDictionary?
        let t0 = Date()
        let out = positionScript?.executeAndReturnError(&err)
        let t1 = Date()
        if let err {
            FileHandle.standardError.write("AS err: \(err)\n".data(using: .utf8)!)
            return nil
        }
        guard let pos = out?.doubleValue else { return nil }
        return (pos, t0, t1, t1.timeIntervalSince(t0))
    }

    private static func extrap(_ st: NowPlaying, at t: Date, micros: Bool) -> Double? {
        micros ? st.computedPositionMicros(at: t) : st.computedPosition(at: t)
    }

    static func run(reader: StreamReader, seconds: Int, csvPath: String?, micros: Bool) {
        let clock = ContinuousClock()
        let start = clock.now
        var samples: [Sample] = []
        var nextTick = 0

        var csv: FileHandle?
        if let csvPath {
            FileManager.default.createFile(atPath: csvPath, contents: nil)
            csv = FileHandle(forWritingAtPath: csvPath)
            csv?.write("t_rel,as_pos,extrap,naive,diff_extrap_ms,diff_naive_ms,anchor_id,anchor_age_ms,rtt_ms\n".data(using: .utf8)!)
        }

        while true {
            let rel = start.duration(to: clock.now).components
            let relSec = Double(rel.seconds) + Double(rel.attoseconds) / 1e18
            if relSec >= Double(seconds) { break }
            if relSec >= Double(nextTick) {
                nextTick += 1
                let st = reader.state
                // Sample AppleScript exactly at the tick on the serial queue;
                // measure t0/t1 around the call.
                if let (pos, t0, _, rtt) = asQueue.sync(execute: { querySpotifyPosition() }) {
                    let mid = t0.addingTimeInterval(rtt / 2)
                    let ex = extrap(st, at: mid, micros: micros)
                    let naive = st.naivePosition
                    let anchorAge = mid.timeIntervalSince(st.anchorReceivedAt)
                    let s = Sample(tRel: relSec, t: mid, asPos: pos, extrap: ex,
                                   naive: naive, anchorID: st.anchorID,
                                   anchorAge: anchorAge, rtt: rtt)
                    samples.append(s)
                    let de = ex.map { ($0 - pos) * 1000 }
                    let dn = naive.map { ($0 - pos) * 1000 }
                    let line = String(
                        format: "%.3f,%.3f,%@,%@,%@,%@,%lld,%.0f,%.1f\n",
                        relSec, pos,
                        ex.map { String(format: "%.3f", $0) } ?? "",
                        naive.map { String(format: "%.3f", $0) } ?? "",
                        de.map { String(format: "%.1f", $0) } ?? "",
                        dn.map { String(format: "%.1f", $0) } ?? "",
                        s.anchorID, anchorAge * 1000, rtt * 1000)
                    csv?.write(line.data(using: .utf8)!)
                    print(String(format: "t=%6.1f as=%8.3f extrap=%@ dE=%@ms anchor=%lld age=%4.0fms rtt=%.0fms",
                                 relSec, pos,
                                 ex.map { String(format: "%8.3f", $0) } ?? "     nil",
                                 de.map { String(format: "%7.1f", $0) } ?? "    nil",
                                 s.anchorID, anchorAge * 1000, rtt * 1000))
                }
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
        csv?.closeFile()
        printStats(samples)
    }

    /// 1/s AS position vs micros-extrapolated position — for the
    /// backgrounded-player test (no stats, just a table).
    static func poll(reader: StreamReader, seconds: Int) {
        let clock = ContinuousClock()
        let start = clock.now
        var nextTick = 0
        while true {
            let rel = start.duration(to: clock.now).components
            let relSec = Double(rel.seconds) + Double(rel.attoseconds) / 1e18
            if relSec >= Double(seconds) { break }
            if relSec >= Double(nextTick) {
                nextTick += 1
                let st = reader.state
                if let (pos, t0, _, rtt) = asQueue.sync(execute: { querySpotifyPosition() }) {
                    let mid = t0.addingTimeInterval(rtt / 2)
                    let ex = st.computedPositionMicros(at: mid)
                    print(String(format: "t=%6.1f as=%8.3f extrapMicros=%@ playing=%@ rtt=%.0fms",
                                 relSec, pos,
                                 ex.map { String(format: "%8.3f", $0) } ?? "     nil",
                                 String(st.playing), rtt * 1000))
                } else {
                    let ex = st.computedPositionMicros(at: Date())
                    print(String(format: "t=%6.1f as=   FAIL   extrapMicros=%@ playing=%@",
                                 relSec,
                                 ex.map { String(format: "%8.3f", $0) } ?? "     nil",
                                 String(st.playing)))
                }
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
    }

    private static func stats(_ vals: [Double]) -> (n: Int, mean: Double, std: Double, maxAbs: Double) {
        guard !vals.isEmpty else { return (0, .nan, .nan, .nan) }
        let mean = vals.reduce(0, +) / Double(vals.count)
        let var_ = vals.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(vals.count)
        let maxAbs = vals.map { abs($0) }.max() ?? .nan
        return (vals.count, mean, var_.squareRoot(), maxAbs)
    }

    private static func printStats(_ samples: [Sample]) {
        let diffs: (Sample) -> Double? = { s in s.extrap.map { ($0 - s.asPos) * 1000 } }
        let de = samples.compactMap(diffs)
        let dn = samples.compactMap { s in s.naive.map { ($0 - s.asPos) * 1000 } }
        let rtt = samples.map { $0.rtt * 1000 }
        let se = stats(de), sn = stats(dn), sr = stats(rtt)
        print("\n===== BENCH RESULTS =====")
        print(String(format: "samples N=%d", se.n))
        print(String(format: "extrapolated vs AppleScript: mean=%.1fms std=%.1fms max|d|=%.1fms", se.mean, se.std, se.maxAbs))
        print(String(format: "naive elapsedTime vs AS:     mean=%.1fms std=%.1fms max|d|=%.1fms", sn.mean, sn.std, sn.maxAbs))
        print(String(format: "AppleScript RTT: mean=%.1fms max=%.1fms", sr.mean, sr.maxAbs))

        // Per-anchor segments (anchor = timestampEpochMicros value).
        var order: [Int64] = []
        var groups: [Int64: [Sample]] = [:]
        for s in samples {
            if groups[s.anchorID] == nil { order.append(s.anchorID) }
            groups[s.anchorID, default: []].append(s)
        }
        print("\nper-anchor bias (extrapolated - AS):")
        for a in order {
            let g = groups[a]!
            let st = stats(g.compactMap(diffs))
            print(String(format: "  anchor %lld: N=%3d mean=%8.1fms std=%6.1fms max|d|=%8.1fms",
                         a, st.n, st.mean, st.std, st.maxAbs))
        }

        // Steady-state: drop samples taken <1.5s after their anchor arrived.
        let steady = samples.filter { $0.anchorAge >= 1.5 }
        let ss = stats(steady.compactMap(diffs))
        print(String(format: "\nsteady-state (anchor_age>=1.5s): N=%d mean=%.1fms std=%.1fms max|d|=%.1fms",
                     ss.n, ss.mean, ss.std, ss.maxAbs))
    }
}
