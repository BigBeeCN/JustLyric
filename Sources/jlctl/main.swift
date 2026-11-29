import Foundation
import LyricsKit
import NowPlaying
import LyricsSources

// jlctl — headless driver for the P1 thin path.
//   jlctl now [--seconds N] [--adapter-dir DIR]
//   jlctl lyrics --title T --artist A [--album X] [--duration-ms N] [--show-removed]

setvbuf(stdout, nil, _IONBF, 0)

var args = Array(CommandLine.arguments.dropFirst())
let cmd = args.isEmpty ? "help" : args.removeFirst()

@MainActor
func opt(_ name: String) -> String? {
    if let i = args.firstIndex(of: "--\(name)"), i + 1 < args.count { return args[i + 1] }
    return args.first(where: { $0.hasPrefix("--\(name)=") })
        .flatMap { $0.components(separatedBy: "=").last }
}

switch cmd {
case "now":
    let seconds = Int(opt("seconds") ?? "60") ?? 60
    let base = opt("adapter-dir")
        ?? ProcessInfo.processInfo.environment["JL_ADAPTER_DIR"]
        ?? "./Vendor/mediaremote-adapter"
    let paths = AdapterPaths.locate(baseDir: base)
    print("adapter: \(paths?.framework ?? "NOT FOUND")")
    await NowCommand.run(seconds: seconds, paths: paths)

case "lyrics":
    guard let title = opt("title"), let artist = opt("artist") else {
        fputs("usage: jlctl lyrics --title T --artist A [--album X] [--duration-ms N] [--show-removed]\n", stderr)
        exit(2)
    }
    await LyricsCommand.run(
        title: title, artist: artist,
        album: opt("album"), durationMs: opt("duration-ms").flatMap(Int.init),
        showRemoved: args.contains("--show-removed"))

default:
    print("""
    usage:
      jlctl now [--seconds N] [--adapter-dir DIR]   fused now-playing + clock
      jlctl lyrics --title T --artist A [--album X] [--duration-ms N] [--show-removed]
    """)
}

// MARK: - now

enum NowCommand {
    static func run(seconds: Int, paths: AdapterPaths?) async {
        let service = await MainActor.run {
            NowPlayingService(adapterPaths: paths)
        }
        await service.start()

        // SIGINT/SIGTERM → synchronous child teardown, then exit.
        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        var signalSources: [DispatchSourceSignal] = []
        for sig in [SIGINT, SIGTERM] {
            let src = DispatchSource.makeSignalSource(signal: sig)
            src.setEventHandler { service.shutdownNow(); exit(130) }
            src.resume()
            signalSources.append(src)
        }

        var lastGen = -1
        var lastPrintedSource = ""
        var lastPrintedMode = ""
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss.SSS"
        let t0 = HostClock.now()

        while HostClock.now() - t0 < Double(seconds) {
            let snap = await MainActor.run { ServiceSnapshot(service) }
            if snap.generation != lastGen || snap.source != lastPrintedSource
                || snap.mode != lastPrintedMode {
                print(String(
                    format: ">>> gen=%d source=%@ mode=%@ track=%@ — %@ | asArtist=%@ mrArtist=%@",
                    snap.generation, snap.source, snap.mode, snap.title,
                    snap.artist, snap.asArtist, snap.mrArtist))
                lastGen = snap.generation
                lastPrintedSource = snap.source
                lastPrintedMode = snap.mode
            }
            print(String(
                format: "[%@] src=%@ mode=%@ playing=%@ pos=%8.3f err=%@ aeRTT=%@ rtt=%@ bias=%@ mr=%@ audio={%@}",
                df.string(from: Date()), snap.source, snap.mode,
                String(snap.playing), snap.position, snap.err, snap.aeRTT,
                snap.rtt, snap.bias, snap.health, snap.audio))
            try? await Task.sleep(for: .milliseconds(250))
        }
        withExtendedLifetime(signalSources) {}
        service.shutdownNow()
    }
}

@MainActor
private struct ServiceSnapshot {
    var generation: Int
    var source: String
    var mode: String
    var audio: String
    var title: String
    var artist: String
    var asArtist: String
    var mrArtist: String
    var playing: Bool
    var position: Double
    var err: String
    var aeRTT: String
    var rtt: String
    var bias: String
    var health: String

    init(_ s: NowPlayingService) {
        generation = s.trackGeneration
        source = s.positionSource.rawValue
        mode = s.arbitrationMode.label
        audio = s.audioOutputting
            .map { b in b.split(separator: ".").dropFirst().joined(separator: ".") }
            .sorted().joined(separator: " ")
        title = s.track?.title ?? "-"
        artist = s.track?.artist ?? "-"
        asArtist = s.diagnostics.lastASArtist ?? "-"
        mrArtist = s.diagnostics.lastMRArtist ?? "-"
        playing = s.playing
        position = s.position
        err = s.diagnostics.lastSampleErrorMs
            .map { String(format: "%+6.1fms", $0) } ?? "   nil "
        aeRTT = s.diagnostics.lastAeRTTMs
            .map { String(format: "%5.1fms", $0) } ?? "  nil "
        rtt = s.diagnostics.lastASRTTMs
            .map { String(format: "%5.1fms", $0) } ?? "  nil "
        bias = s.diagnostics.lastMidBiasMs
            .map { String(format: "%+5.1fms", $0) } ?? "  nil "
        health = "\(s.adapterHealth)"
    }
}

// MARK: - lyrics

enum LyricsCommand {
    static func run(title: String, artist: String,
                    album: String?, durationMs: Int?,
                    showRemoved: Bool = false) async {
        let artists = artist
            .components(separatedBy: CharacterSet(charactersIn: ",;"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let query = TrackQuery(title: title, artists: artists,
                               album: album, durationMs: durationMs)

        // Search first so every candidate + score/reject reason prints.
        let provider = QQProvider()
        let candidates: [LyricsSearchCandidate]
        do {
            candidates = try await provider.search(query)
        } catch {
            print("FAILED search: \(error)")
            return
        }
        print("search: \(candidates.count) candidates")
        let evals = CandidateSelector.evaluate(candidates, for: query)
        for e in evals.prefix(10) {
            let c = e.candidate
            switch e.outcome {
            case .scored(let s):
                print(String(format: "  [%2d] %@ — %@ %@",
                             s, c.title, c.artists.joined(separator: ", "),
                             c.durationMs.map { "(\($0)ms)" } ?? ""))
            case .rejected(let r):
                print("  [REJ] \(c.title) — \(c.artists.joined(separator: ", ")): \(r)")
            }
        }

        let report = await LyricsService(provider: provider).fetch(query)
        print("fetch \(report.elapsedMs) ms")
        switch report.result {
        case .hit(let doc, let c, let score):
            print("HIT score=\(score) \(c.title) — \(c.artists.joined(separator: ", "))")
            if let cl = report.cleaning {
                print("cleaning: \(cl.summary)")
                if showRemoved {
                    for rule in ["credits", "title", "sections",
                                 "interleave", "fakegrid"] {
                        guard let list = cl.removed[rule],
                              !list.isEmpty else { continue }
                        print("  removed \(rule) (\(list.count)):")
                        for t in list { print("    - \(t)") }
                    }
                } else {
                    for (rule, ex) in cl.examples
                            .sorted(by: { $0.key < $1.key }) {
                        print("  \(rule) e.g.: \(ex.joined(separator: " | "))")
                    }
                }
            }
            if let q = report.quality {
                let cov = q.coverage.map { String(format: "%.0f%%", $0 * 100) } ?? "n/a"
                print("quality: \(q.syncLevel.rawValue) lines=\(q.lineCount) "
                      + "sylRatio=\(String(format: "%.2f", q.syllableLineRatio)) "
                      + "coverage=\(cov)\(q.suspectTruncated ? " TRUNCATED" : "")")
            }
            let translations = doc.lines.filter { $0.translation != nil }.count
            print("syncLevel=\(doc.syncLevel.rawValue) lines=\(doc.lines.count) "
                  + "credits=\(doc.credits.count) translations=\(translations)")
            for line in doc.lines.prefix(8) {
                let mm = line.startMs / 60000
                let ss = (line.startMs % 60000) / 1000
                let ms = line.startMs % 1000
                print(String(format: "  [%02d:%02d.%03d] %@", mm, ss, ms, line.text))
                if let tr = line.translation {
                    print("            ↳ \(tr)")
                }
            }
        case .noResult(let reasons):
            print("NORESULT: \(reasons.joined(separator: "; "))")
        case .failed(let err):
            print("FAILED: \(err)")
        }
    }
}
