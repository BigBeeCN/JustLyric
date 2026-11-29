import Foundation
import AppKit
import LyricsKit

/// One Apple-Event position/metadata sample.
public struct ASSample: Sendable, Hashable {
    public var position: Double     // seconds
    public var host: Double         // monotonic host at in-script epoch midpoint
    public var rtt: Double          // full IPC round trip (send→receive)
    public var aeRTT: Double        // Apple-Event RTT measured inside the helper (t1−t0)
    public var ipcRTT: Double       // same as rtt — kept explicit for diagnostics
    public var midBias: Double      // process-midpoint − in-script-midpoint (the bias we removed)
    public var playing: Bool
    public var title: String?
    public var artist: String?
    public var album: String?
    public var durationMs: Int?
    public var trackID: String?
    public var artworkUrl: String?
    /// Application `sound volume` (0–100) — Spotify/Music only.
    public var volume: Int?

    public init(position: Double, host: Double, rtt: Double, aeRTT: Double,
                midBias: Double, playing: Bool, title: String?, artist: String?,
                album: String?, durationMs: Int?, trackID: String?,
                artworkUrl: String? = nil, volume: Int? = nil) {
        self.position = position
        self.host = host
        self.rtt = rtt
        self.aeRTT = aeRTT
        self.ipcRTT = rtt
        self.midBias = midBias
        self.playing = playing
        self.title = title
        self.artist = artist
        self.album = album
        self.durationMs = durationMs
        self.trackID = trackID
        self.artworkUrl = artworkUrl
        self.volume = volume
    }
}

/// Persistent `/usr/bin/osascript -l JavaScript` helper reading one command
/// per line on stdin and replying JSON on stdout. The helper brackets the
/// Apple Events with t0/t1 *inside the script*, so the sample's host is the
/// true epoch midpoint (~25 ms aeRTT) — not the process midpoint (~100 ms
/// early for spawn-per-call). ONE serial owner; a player is never scripted
/// unless NSRunningApplication says it is running (the event would launch
/// it). Replies time out at 2 s ⇒ failed sample + helper restart with
/// exponential backoff.
public final class AppleScriptBridge: @unchecked Sendable {
    // @unchecked: all mutable state is confined to `queue`; `terminateLock`
    // guards the synchronous kill path.
    public static let spotify = "com.spotify.client"
    public static let music = "com.apple.Music"
    public static let supportedPlayers = [spotify, music]

    private let queue = DispatchQueue(label: "justlyric.applescript.serial")

    private var proc: Process?
    private var stdin: FileHandle?
    private var lineBuffer = Data()
    /// In-flight requests pair with replies in write order — the helper
    /// answers every line it gets. A FIFO lets transport commands ride
    /// between the 4 Hz sample polls instead of being dropped whenever
    /// a poll happens to be in flight.
    private enum PendingRequest {
        case sample(CheckedContinuation<ASSample?, Never>, sendHost: Double,
                    bundle: String)
        case command(CheckedContinuation<Bool, Never>)
    }
    private var pending: [PendingRequest] = []
    private var timeoutItem: DispatchWorkItem?
    private var backoff: Double = 0          // seconds before next respawn allowed
    private var respawnNotBefore: Double = 0 // host time

    private let terminateLock = NSLock()
    private var procToTerminate: Process?

    public init() {}

    public func isPlayerRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// Synchronous kill — safe to call during app teardown.
    public nonisolated func terminateNow() {
        terminateLock.lock()
        let p = procToTerminate
        procToTerminate = nil
        terminateLock.unlock()
        guard let p, p.isRunning else { return }
        p.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.7) {
            if p.isRunning { kill(p.processIdentifier, SIGKILL) }
        }
    }

    public func sample(bundleID: String) async -> ASSample? {
        guard Self.supportedPlayers.contains(bundleID),
              isPlayerRunning(bundleID) else { return nil }
        return await withCheckedContinuation { cont in
            queue.async { [self] in
                let cmd = bundleID == Self.spotify ? "spotify" : "music"
                guard send(command: cmd) else {
                    cont.resume(returning: nil); return }
                pending.append(.sample(cont, sendHost: HostClock.now(),
                                       bundle: bundleID))
                armTimeout()
            }
        }
    }

    /// Send a transport command ("playpause" | "next" | "previous") to a
    /// supported player. The helper replies `{ok:…}`; nil/false on any
    /// failure or contention. Never touches a player that isn't running.
    public func command(bundleID: String, verb: String) async -> Bool {
        guard Self.supportedPlayers.contains(bundleID),
              isPlayerRunning(bundleID) else { return false }
        return await withCheckedContinuation { cont in
            queue.async { [self] in
                let player = bundleID == Self.spotify ? "spotify" : "music"
                guard send(command: player + ":" + verb) else {
                    cont.resume(returning: false); return
                }
                pending.append(.command(cont))
                armTimeout()
            }
        }
    }

    /// Replies time out at 2 s; armed whenever the queue goes from
    /// empty to non-empty and re-armed after each reply.
    private func armTimeout() {
        timeoutItem?.cancel()
        timeoutItem = nil
        guard !pending.isEmpty else { return }
        let item = DispatchWorkItem { [weak self] in self?.onTimeout() }
        timeoutItem = item
        queue.asyncAfter(deadline: .now() + 2.0, execute: item)
    }

    // MARK: - helper lifecycle (queue-confined)

    private func helperURL() -> URL? {
        Bundle.module.url(forResource: "aplayer", withExtension: "jxa")
    }

    private func ensureHelper() -> Bool {
        if let p = proc, p.isRunning { return true }
        guard HostClock.now() >= respawnNotBefore,
              let script = helperURL() else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-l", "JavaScript", script.path]
        let inPipe = Pipe(), outPipe = Pipe()
        p.standardInput = inPipe
        p.standardOutput = outPipe
        p.standardError = FileHandle.nullDevice
        outPipe.fileHandleForReading.readabilityHandler = { [weak self] fh in
            let data = fh.availableData
            guard !data.isEmpty, let self else { return }
            self.queue.async { self.consumeStdout(data) }
        }
        p.terminationHandler = { [weak self] p2 in
            guard let self else { return }
            self.queue.async { self.onExit(p2) }
        }
        do {
            try p.run()
        } catch {
            return false
        }
        proc = p
        stdin = inPipe.fileHandleForWriting
        terminateLock.lock()
        procToTerminate = p
        terminateLock.unlock()
        return true
    }

    private func send(command: String) -> Bool {
        guard ensureHelper(), let stdin else { return false }
        do {
            try stdin.write(contentsOf: Data((command + "\n").utf8))
            return true
        } catch {
            restartHelper()
            return false
        }
    }

    private func consumeStdout(_ data: Data) {
        lineBuffer.append(data)
        while let nl = lineBuffer.firstIndex(of: 0x0a) {
            let line = lineBuffer.prefix(nl)
            lineBuffer = lineBuffer.dropFirst(nl + 1)
            handleReply(line: Data(line))
        }
    }

    private func handleReply(line: Data) {
        guard !pending.isEmpty else { return }
        let req = pending.removeFirst()
        armTimeout()
        backoff = 0
        let obj = try? JSONSerialization.jsonObject(with: line)
            as? [String: Any]
        switch req {
        case .command(let cont):
            cont.resume(returning: obj?["ok"] as? Bool ?? false)
        case .sample(let cont, let sendHost, let bundle):
            guard let obj, obj["error"] == nil else {
                cont.resume(returning: nil)
                return
            }
            cont.resume(returning: makeSample(
                dict: obj, sendHost: sendHost,
                recvHost: HostClock.now(), bundle: bundle))
        }
    }

    private func makeSample(dict: [String: Any], sendHost: Double,
                            recvHost: Double, bundle: String) -> ASSample {
        let playing = (dict["state"] as? String) == "playing"
        let t0 = dict["t0"] as? Double ?? 0
        let t1 = dict["t1"] as? Double ?? t0
        let midEpoch = (t0 + t1) / 2
        let host = recvHost - (Date().timeIntervalSince1970 - midEpoch)
        let procMid = (sendHost + recvHost) / 2
        let dur = dict["duration"] as? Double
        let durMs = dur.map { bundle == Self.spotify ? Int($0) : Int($0 * 1000) }
        func str(_ k: String) -> String? {
            (dict[k] as? String).flatMap { $0.isEmpty ? nil : $0 }
        }
        return ASSample(
            position: dict["pos"] as? Double ?? 0,
            host: host,
            rtt: recvHost - sendHost,
            aeRTT: max(0, t1 - t0),
            midBias: procMid - host,
            playing: playing,
            title: str("name"), artist: str("artist"), album: str("album"),
            durationMs: durMs, trackID: str("id"),
            artworkUrl: str("artwork"),
            volume: dict["volume"] as? Int)
    }

    private func onTimeout() {
        guard !pending.isEmpty else { return }
        let reqs = pending
        pending.removeAll()
        timeoutItem = nil
        for r in reqs {
            switch r {
            case .sample(let c, _, _): c.resume(returning: nil)
            case .command(let c): c.resume(returning: false)
            }
        }
        restartHelper()
    }

    private func onExit(_ p: Process) {
        guard p === proc else { return }
        proc = nil
        stdin = nil
        terminateLock.lock()
        procToTerminate = nil
        terminateLock.unlock()
        if !pending.isEmpty {
            let reqs = pending
            pending.removeAll()
            timeoutItem?.cancel()
            timeoutItem = nil
            for r in reqs {
                switch r {
                case .sample(let c, _, _): c.resume(returning: nil)
                case .command(let c): c.resume(returning: false)
                }
            }
        }
        backoff = min(backoff == 0 ? 1 : backoff * 2, 30)
        respawnNotBefore = HostClock.now() + backoff
    }

    private func restartHelper() {
        if let p = proc, p.isRunning { p.terminate() }
        proc = nil
        stdin = nil
        terminateLock.lock()
        procToTerminate = nil
        terminateLock.unlock()
        backoff = min(backoff == 0 ? 1 : backoff * 2, 30)
        respawnNotBefore = HostClock.now() + backoff
    }
}
