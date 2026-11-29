import SwiftUI
import NowPlaying
import LyricsKit
import LyricsSources
import LyricsUI

/// Debug side panel: player, clock source, adapter health, fetch
/// diagnostics. Toggled with ⌘⇧D; sits beside the lyrics.
///
/// P3b §7: NowPlayingService diagnostics write ~30 Hz — reading them in
/// body re-evaluated the whole HUD every write and measurably caused
/// frame hitches. All live reads therefore go through `capture()` into a
/// plain `HUDData` snapshot refreshed at 2 Hz; body reads only `data`.
struct DebugHUD: View {
    var service: NowPlayingService
    var session: LyricsSession
    var stats: FrameStats?

    @State private var data = HUDData()

    /// Everything the HUD displays, captured in one pass and
    /// preformatted as a single monospaced block — one Text node instead
    /// of ~25 HStack rows keeps the 2 Hz re-layout under a millisecond
    /// (per-row bodies measurably caused >20 ms hitches).
    struct HUDData {
        var text = ""
        var offsetMs = 0

        init() {}
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: data.text)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Button("−50ms") { session.bumpOffset(-50) }
                        .buttonStyle(.bordered).controlSize(.mini)
                    Button("+50ms") { session.bumpOffset(50) }
                        .buttonStyle(.bordered).controlSize(.mini)
                    if data.offsetMs != 0 {
                        Button("reset") { session.resetOffset() }
                            .buttonStyle(.bordered).controlSize(.mini)
                    }
                }
                .padding(.top, 4)
            }
            .padding(10)
        }
        .font(.system(size: 10, design: .monospaced))
        .frame(width: 320)
        .background(Color(white: 0.1))
        .task { await snapshotLoop() }
    }

    /// 2 Hz snapshot loop — the ONLY place service/session are read.
    private func snapshotLoop() async {
        while !Task.isCancelled {
            data = capture()
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    private func capture() -> HUDData {
        var d = HUDData()
        var lines: [String] = []
        func r(_ k: String, _ v: String) {
            lines.append(k.padding(toLength: 13, withPad: " ",
                                   startingAt: 0) + v)
        }
        r("player", service.track?.playerBundleID ?? "—")
        r("mode", service.arbitrationMode.label)
        r("source", service.positionSource.rawValue)
        let b = service.audioOutputting
        r("audio out", b.isEmpty ? "—"
            : b.map { Self.shortBundle($0) }.sorted()
              .joined(separator: " "))
        let p = service.clock.position(atHost: HostClock.now())
        let mm = Int(p) / 60, ss = Int(p) % 60
        let ms = Int((p * 1000).truncatingRemainder(dividingBy: 1000))
        r("position", String(format: "%02d:%02d.%03d",
                             mm, ss, max(0, ms)))
        r("playing/rate", "\(service.playing) / \(service.clock.rate)")
        let dg = service.diagnostics
        r("sample err", Self.fmt(dg.lastSampleErrorMs))
        r("AS RTT", Self.fmt(dg.lastASRTTMs))
        r("AE RTT", Self.fmt(dg.lastAeRTTMs))
        r("mid bias", Self.fmt(dg.lastMidBiasMs))
        r("MR health", "\(service.adapterHealth) "
            + "restarts=\(dg.adapterRestartCount)")
        r("MR anchor", Self.fmt(dg.mrAnchorAgeMs))
        r("MR−AS diff", Self.fmt(dg.mrMinusASMs))
        r("lyrics", lyricsState)
        if let c = session.chosen {
            let score = session.chosenScore ?? 0
            r("candidate", "\(c.title) — "
                + c.artists.joined(separator: ", ")
                + " \(c.durationMs.map { "\($0)ms" } ?? "")"
                + " score=" + (score == 0 ? "—"
                               : String(format: "%.1f", score)))
        }
        for s in session.sourceStatusText { r("src", s) }
        if let bf = session.backfill {
            r("backfill", "+\(bf.count) from \(bf.from.displayName)")
        }
        r("fetch", session.fetchMs.map { "\($0) ms" } ?? "—")
        r("cleaning", session.cleaning?.summary ?? "—")
        r("quality", qualityText)
        d.offsetMs = session.trackOffsetMs
        r("offset", "\(d.offsetMs) ms"
            + (d.offsetMs != 0 ? " (saved)" : ""))
        if let stats {
            stats.refresh(refreshHz: DisplayMetrics.refreshHz)
            r("frames", String(format: "%.0fHz ", DisplayMetrics.refreshHz)
                + stats.hudLine)
        }
        d.text = lines.joined(separator: "\n")
        return d
    }

    /// "com.google.Chrome.helper" → "google.Chrome.helper"
    static func shortBundle(_ b: String) -> String {
        let parts = b.split(separator: ".")
        guard parts.count > 1 else { return b }
        return parts.dropFirst().joined(separator: ".")
    }

    private var lyricsState: String {
        switch session.state {
        case .idle: return "idle"
        case .loading: return "loading"
        case .loaded(let d):
            var s = "loaded \(d.syncLevel.rawValue) \(d.lines.count)L"
            if session.isProvisional { s += " [provisional]" }
            if session.isCacheHit { s += " [缓存]" }
            if session.isManual { s += " [手动]" }
            return s
        case .instrumental: return "instrumental 纯音乐"
        case .noResult(let r): return "noResult: \(r.first ?? "")"
        case .failed(let e): return "failed: \(e)"
        }
    }

    private var qualityText: String {
        guard let q = session.quality else { return "—" }
        let cov = q.coverage.map { "\(Int($0 * 100))%" } ?? "n/a"
        return "\(q.syncLevel.rawValue) cov \(cov)"
            + (q.suspectTruncated ? " TRUNCATED" : "")
    }

    private static func fmt(_ v: Double?) -> String {
        v.map { String(format: "%+.0f ms", $0) } ?? "—"
    }

}
