import Foundation

/// Merges mediaremote-adapter stream payloads into a now-playing state dict.
/// `{"type":"data","diff":bool,"payload":{...}}` lines; null ⇒ delete key,
/// diff=false ⇒ full replace. Pure + synchronous for testability —
/// [String: Any] stays on the caller's side (AdapterProcess actor or service).
public struct PayloadMerger {
    public private(set) var state: [String: Any] = [:]

    public init() {}

    /// Feed one raw JSONL line; returns the merged payload keys when it was
    /// a data message, nil otherwise (e.g. status lines the adapter emits).
    @discardableResult
    public mutating func feed(line: Data) -> [String]? {
        guard let obj = try? JSONSerialization.jsonObject(with: line)
                as? [String: Any],
              (obj["type"] as? String) == "data",
              let payload = obj["payload"] as? [String: Any] else { return nil }
        let isDiff = (obj["diff"] as? Bool) ?? false
        if !isDiff { state.removeAll() }
        merge(payload)
        return payload.keys.sorted()
    }

    private mutating func merge(_ payload: [String: Any]) {
        for (k, v) in payload {
            if v is NSNull { state.removeValue(forKey: k) } else { state[k] = v }
        }
    }
}

/// Typed view of a merged now-playing dict (values in µs under `--micros`).
public struct MRSnapshot: Sendable, Hashable {
    public var bundleIdentifier: String?
    public var parentBundleIdentifier: String?
    public var processIdentifier: Int?
    public var title: String?
    public var artist: String?
    public var album: String?
    public var durationMs: Int?
    public var elapsedSec: Double?
    public var anchorHost: Double?     // monotonic host time matching elapsedSec
    public var timestampEpochSec: Double?
    public var playbackRate: Double
    public var playing: Bool
    public var receivedHost: Double    // monotonic host time when parsed

    public init(state: [String: Any], receivedHost: Double) {
        self.bundleIdentifier = state["bundleIdentifier"] as? String
        self.parentBundleIdentifier =
            state["parentApplicationBundleIdentifier"] as? String
        self.processIdentifier = (state["processIdentifier"] as? NSNumber)?.intValue
        self.title = state["title"] as? String
        self.artist = state["artist"] as? String
        self.album = state["album"] as? String
        self.receivedHost = receivedHost
        if let d = (state["durationMicros"] as? NSNumber)?.doubleValue {
            durationMs = Int(d / 1000)
        } else if let d = (state["duration"] as? NSNumber)?.doubleValue {
            durationMs = Int(d * 1000)
        }
        if let e = (state["elapsedTimeMicros"] as? NSNumber)?.doubleValue {
            elapsedSec = e / 1e6
        } else if let e = (state["elapsedTime"] as? NSNumber)?.doubleValue {
            elapsedSec = e
        }
        if let ts = (state["timestampEpochMicros"] as? NSNumber)?.doubleValue {
            timestampEpochSec = ts / 1e6
        }
        // ts (epoch) → host: host = hostNow − (epochNow − tsEpoch)
        if let ts = timestampEpochSec {
            anchorHost = receivedHost - (Date().timeIntervalSince1970 - ts)
        }
        playbackRate = (state["playbackRate"] as? NSNumber)?.doubleValue ?? 1.0
        playing = (state["playing"] as? Bool) ?? false
    }

    /// The player's reported app — parent bundle for browser helpers.
    public var effectiveBundleID: String? {
        parentBundleIdentifier ?? bundleIdentifier
    }

    /// Extrapolated position at `host`, using the elapsed/anchor pair.
    public func position(atHost host: Double) -> Double? {
        guard let elapsedSec, let anchorHost else { return nil }
        return elapsedSec + max(0, host - anchorHost) * playbackRate
    }
}
