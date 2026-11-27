import Foundation

/// Merged now-playing state from mediaremote-adapter stream payloads.
struct NowPlaying {
    var title: String?
    var artist: String?
    var album: String?
    var bundleIdentifier: String?
    var playing: Bool = false
    var playbackRate: Double = 1.0
    var elapsedTime: Double?      // seconds at `timestamp`
    var timestamp: Date?          // wall clock when elapsedTime was captured
    var duration: Double?         // seconds
    var elapsedTimeMicros: Int64?     // µs variants emitted under --micros
    var timestampEpochMicros: Int64?  // epoch µs when elapsedTimeMicros was captured
    var durationMicros: Int64?
    var elapsedTimeNowMicros: Int64?
    var anchorID: Int64 = 0
    var anchorReceivedAt: Date = .distantPast  // wall clock when current anchor merged
    var artworkBytes: Int = 0
    var raw: [String: Any] = [:]

    /// elapsed + (now - timestamp) * rate — the only correct live position.
    func computedPosition(at now: Date) -> Double? {
        guard let elapsedTime, let timestamp else { return nil }
        return elapsedTime + now.timeIntervalSince(timestamp) * playbackRate
    }

    /// elapsedTimeMicros + (nowEpoch − timestampEpochMicros) × rate.
    func computedPositionMicros(at now: Date) -> Double? {
        guard let elapsedTimeMicros, let timestampEpochMicros else { return nil }
        let nowMicros = now.timeIntervalSince1970 * 1_000_000
        return Double(elapsedTimeMicros) / 1e6
            + (nowMicros - Double(timestampEpochMicros)) / 1e6 * playbackRate
    }

    /// Stale "naive" position for comparison (elapsedTime or its µs variant).
    var naivePosition: Double? {
        if let elapsedTimeMicros { return Double(elapsedTimeMicros) / 1e6 }
        return elapsedTime
    }

    static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parseDate(_ any: Any?) -> Date? {
        guard let s = any as? String else { return nil }
        return isoFrac.date(from: s) ?? iso.date(from: s)
    }

    mutating func merge(_ payload: [String: Any]) {
        for (k, v) in payload {
            if v is NSNull { raw.removeValue(forKey: k) } else { raw[k] = v }
        }
        title = raw["title"] as? String
        artist = raw["artist"] as? String
        album = raw["album"] as? String
        bundleIdentifier = raw["bundleIdentifier"] as? String
        playing = (raw["playing"] as? Bool) ?? false
        playbackRate = (raw["playbackRate"] as? Double) ?? (raw["playbackRate"] as? NSNumber)?.doubleValue ?? 1.0
        elapsedTime = (raw["elapsedTime"] as? NSNumber)?.doubleValue
        timestamp = Self.parseDate(raw["timestamp"])
        duration = (raw["duration"] as? NSNumber)?.doubleValue
        elapsedTimeMicros = (raw["elapsedTimeMicros"] as? NSNumber)?.int64Value
        timestampEpochMicros = (raw["timestampEpochMicros"] as? NSNumber)?.int64Value
        durationMicros = (raw["durationMicros"] as? NSNumber)?.int64Value
        elapsedTimeNowMicros = (raw["elapsedTimeNowMicros"] as? NSNumber)?.int64Value
        let anchor = timestampEpochMicros
            ?? timestamp.map { Int64($0.timeIntervalSince1970 * 1_000_000) }
        if let anchor, anchor != anchorID {
            anchorID = anchor
            anchorReceivedAt = Date()
        }
        if let b64 = raw["artworkData"] as? String,
           let data = Data(base64Encoded: b64) {
            artworkBytes = data.count
        } else if raw["artworkData"] == nil {
            artworkBytes = 0
        }
    }
}

/// Spawns the perl adapter in `stream` mode and reads JSONL updates.
final class StreamReader: @unchecked Sendable {
    private(set) var state = NowPlaying()
    private var process: Process?
    private var lastSeq = 0
    private var onUpdate: ((Bool, [String]) -> Void)?  // (isDiff, changedKeys)

    let scriptPath: String
    let frameworkPath: String
    let extraArgs: [String]
    var payloadLogPath: String?
    private var payloadLog: FileHandle?

    init(script: String, framework: String, args: [String] = ["--no-artwork"]) {
        scriptPath = script
        frameworkPath = framework
        extraArgs = args
    }

    func start(onUpdate: @escaping (Bool, [String]) -> Void) throws {
        self.onUpdate = onUpdate
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [scriptPath, frameworkPath, "stream"] + extraArgs
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        try p.run()
        process = p
        let fh = pipe.fileHandleForReading
        Thread.detachNewThread { [weak self] in
            var buf = Data()
            while true {
                let chunk = fh.availableData  // single read(); empty = EOF
                if chunk.isEmpty { break }
                buf.append(chunk)
                while let nl = buf.firstIndex(of: 0x0A) {
                    let line = buf.subdata(in: 0..<nl)
                    buf.removeSubrange(0...nl)
                    self?.handle(line: line)
                }
            }
        }
    }

    func stop() {
        process?.terminate()
    }

    private func handle(line: Data) {
        guard !line.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let payload = obj["payload"] as? [String: Any] else { return }
        let isDiff = (obj["diff"] as? Bool) ?? false
        logPayload(payload, isDiff: isDiff)
        let changed = payload.keys.sorted()
        state.merge(payload)
        onUpdate?(isDiff, changed)
    }

    private static let recvDf: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private func logPayload(_ payload: [String: Any], isDiff: Bool) {
        guard let payloadLogPath else { return }
        if payloadLog == nil {
            FileManager.default.createFile(atPath: payloadLogPath, contents: nil)
            payloadLog = FileHandle(forWritingAtPath: payloadLogPath)
        }
        let e = (payload["elapsedTimeMicros"] as? NSNumber)?.int64Value
            ?? (payload["elapsedTime"] as? NSNumber).map { Int64($0.doubleValue * 1e6) }
        let ts = (payload["timestampEpochMicros"] as? NSNumber)?.int64Value
        let tsS = ts.map { String($0) } ?? (payload["timestamp"] as? String ?? "")
        let rate = (payload["playbackRate"] as? NSNumber)?.doubleValue
        let line = String(
            format: "%@ diff=%@ elapsed=%@ ts=%@ rate=%@ playing=%@ title=%@\n",
            Self.recvDf.string(from: Date()), String(isDiff),
            e.map { String($0) } ?? "-", tsS,
            rate.map { String(format: "%.3f", $0) } ?? "-",
            (payload["playing"] as? Bool).map { String($0) } ?? "-",
            (payload["title"] as? String) ?? "-")
        payloadLog?.write(line.data(using: .utf8)!)
    }

    func waitExit() { process?.waitUntilExit() }
}
