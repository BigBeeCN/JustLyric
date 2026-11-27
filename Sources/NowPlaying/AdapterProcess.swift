import Foundation

/// Spawns `/usr/bin/perl <pl> <framework> <testclient> stream --micros
/// --no-artwork`, yields raw JSONL lines, restarts on exit with backoff.
/// Reads via `readabilityHandler` + `availableData` (never `read(upToCount:)`,
/// which blocks until the buffer fills).
public actor AdapterProcess {

    public enum Health: Sendable, Hashable {
        case starting
        case running(since: Date)
        case restarting(attempt: Int, lastError: String)
        case unavailable(reason: String)
    }

    public enum Event: Sendable {
        case line(Data)
        case health(Health)
    }

    /// Line splitter run on the pipe handler's serial queue — keeps chunk
    /// ordering without relying on Task scheduling order.
    private final class LineSplitter: @unchecked Sendable {
        private var buffer = Data()
        private let yield: (Data) -> Void
        init(yield: @escaping (Data) -> Void) { self.yield = yield }
        func feed(_ chunk: Data) {
            buffer.append(chunk)
            while let nl = buffer.firstIndex(of: 0x0A) {
                let line = buffer.subdata(in: 0..<nl)
                buffer.removeSubrange(0...nl)
                if !line.isEmpty { yield(line) }
            }
        }
    }

    public private(set) var health: Health = .starting
    public private(set) var restartCount = 0

    private let paths: AdapterPaths?
    private let stream: AsyncStream<Event>
    private let continuation: AsyncStream<Event>.Continuation
    private var splitter: LineSplitter?
    private var process: Process? {
        didSet { killTarget.set(process) }
    }
    private var running = false
    private var lastSpawn = Date.distantPast
    private var backoffStep = 0
    /// Lock-protected mirror of `process` for the nonisolated kill path.
    nonisolated private let killTarget = KillTarget()
    private final class KillTarget: @unchecked Sendable {
        private let lock = NSLock()
        private var p: Process?
        func set(_ p: Process?) { lock.lock(); self.p = p; lock.unlock() }
        func get() -> Process? { lock.lock(); defer { lock.unlock() }; return p }
    }

    public init(paths: AdapterPaths?) {
        self.paths = paths
        var cont: AsyncStream<Event>.Continuation!
        stream = AsyncStream { cont = $0 }
        continuation = cont
    }

    public var events: AsyncStream<Event> { stream }

    public func start() {
        guard !running else { return }
        running = true
        guard let paths else {
            setHealth(.unavailable(reason: "adapter files not found"))
            return
        }
        guard paths.exists else {
            setHealth(.unavailable(
                reason: "adapter not bootstrapped (scripts/bootstrap-adapter.sh)"))
            return
        }
        spawn(paths)
    }

    public func stop() {
        running = false
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
        continuation.finish()
    }

    /// Synchronous kill — safe during app teardown when async `stop()`
    /// would be dropped with the process exit. SIGTERM, then SIGKILL
    /// after a brief wait.
    public nonisolated func terminateNow() {
        guard let p = killTarget.get(), p.isRunning else { return }
        p.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.7) {
            if p.isRunning { kill(p.processIdentifier, SIGKILL) }
        }
    }

    deinit {
        process?.terminate()
    }

    // MARK: - Spawn

    private func spawn(_ paths: AdapterPaths) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [paths.script, paths.framework, paths.testClient,
                       "stream", "--micros", "--no-artwork"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice

        let split = LineSplitter { [weak self] line in
            // AsyncStream continuation is thread-safe; yields preserve order.
            self?.emit(line)
        }
        splitter = split
        out.fileHandleForReading.readabilityHandler = { fh in
            // availableData = one read(); empty means EOF.
            let chunk = fh.availableData
            if !chunk.isEmpty { split.feed(chunk) }
        }

        p.terminationHandler = { [weak self] proc in
            Task { await self?.onExit(proc) }
        }

        do {
            try p.run()
            process = p
            lastSpawn = Date()
            setHealth(.running(since: Date()))
        } catch {
            scheduleRestart(reason: "spawn failed: \(error.localizedDescription)")
        }
    }

    private nonisolated func emit(_ line: Data) {
        continuation.yield(.line(line))
    }

    private func onExit(_ p: Process) {
        guard p === process else { return }
        process = nil
        guard running else { return }
        scheduleRestart(reason: "exit status \(p.terminationStatus)")
    }

    // MARK: - Backoff

    private func scheduleRestart(reason: String) {
        restartCount += 1
        // Healthy for >60 s ⇒ reset the backoff ladder.
        if Date().timeIntervalSince(lastSpawn) > 60 { backoffStep = 0 }
        let delay = min([1, 2, 4, 8, 16, 30][min(backoffStep, 5)], 30)
        backoffStep += 1
        setHealth(.restarting(attempt: restartCount, lastError: reason))
        let stepDelay = TimeInterval(delay)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(stepDelay))
            guard let self else { return }
            if await self.running, let paths = self.paths {
                await self.spawn(paths)
            }
        }
    }

    private func setHealth(_ h: Health) {
        health = h
        continuation.yield(.health(h))
    }
}
