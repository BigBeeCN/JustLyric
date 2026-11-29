import SwiftUI
import NowPlaying
import LyricsKit
import LyricsSources
import LyricsUI

/// Debug side panel: player, clock source, adapter health, fetch diagnostics.
/// Toggled with ⌘⇧D; sits beside the lyrics, never overlaid on them.
struct DebugHUD: View {
    var service: NowPlayingService
    var session: LyricsSession
    var stats: FrameStats?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 3) {
                row("player", service.track?.playerBundleID ?? "—")
                row("mode", service.arbitrationMode.label)
                row("source", service.positionSource.rawValue)
                row("audio out", audioText)
                row("position", posString)
                row("playing/rate", "\(service.playing) / \(service.clock.rate)")
                row("sample err", fmt(service.diagnostics.lastSampleErrorMs))
                row("AS RTT", fmt(service.diagnostics.lastASRTTMs))
                row("AE RTT", fmt(service.diagnostics.lastAeRTTMs))
                row("mid bias", fmt(service.diagnostics.lastMidBiasMs))
                row("MR health",
                    "\(service.adapterHealth) restarts=\(service.diagnostics.adapterRestartCount)")
                row("MR anchor age", fmt(service.diagnostics.mrAnchorAgeMs))
                row("MR−AS diff", fmt(service.diagnostics.mrMinusASMs))
                row("lyrics", lyricsState)
                if let c = session.chosen {
                    row("candidate",
                        "\(c.title) — \(c.artists.joined(separator: ", ")) \(c.durationMs.map { "\($0)ms" } ?? "") score=\(String(format: "%.1f", session.chosenScore ?? 0))")
                }
                ForEach(Array(session.sourceStatusText.enumerated()),
                        id: \.offset) { _, s in
                    row("src", s)
                }
                if let b = session.backfill {
                    row("backfill", "+\(b.count) from \(b.from.displayName)")
                }
                row("fetch", session.fetchMs.map { "\($0) ms" } ?? "—")
                row("cleaning", session.cleaning?.summary ?? "—")
                row("quality", qualityText)
                row("offset", "\(session.trackOffsetMs) ms"
                    + (session.trackOffsetMs != 0 ? " (saved)" : ""))
                if let stats {
                    // 1 Hz poll — stats are intentionally not observable.
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let _ = stats.refresh(
                            refreshHz: DisplayMetrics.refreshHz)
                        row("frames", String(format: "%.0fHz ",
                                DisplayMetrics.refreshHz) + stats.hudLine)
                    }
                }

                HStack(spacing: 8) {
                    Button("−50ms") { session.bumpOffset(-50) }
                        .buttonStyle(.bordered).controlSize(.mini)
                    Button("+50ms") { session.bumpOffset(50) }
                        .buttonStyle(.bordered).controlSize(.mini)
                    if session.trackOffsetMs != 0 {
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
    }

    private var audioText: String {
        let b = service.audioOutputting
        guard !b.isEmpty else { return "—" }
        return b.map { Self.shortBundle($0) }.sorted().joined(separator: " ")
    }

    /// "com.google.Chrome.helper" → "google.Chrome.helper"
    static func shortBundle(_ b: String) -> String {
        let parts = b.split(separator: ".")
        guard parts.count > 1 else { return b }
        return parts.dropFirst().joined(separator: ".")
    }

    private var posString: String {
        let p = service.clock.position(atHost: HostClock.now())
        let mm = Int(p) / 60, ss = Int(p) % 60
        let ms = Int((p * 1000).truncatingRemainder(dividingBy: 1000))
        return String(format: "%02d:%02d.%03d", mm, ss, max(0, ms))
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

    private func fmt(_ v: Double?) -> String {
        v.map { String(format: "%+.0f ms", $0) } ?? "—"
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(k).foregroundStyle(.secondary)
                .frame(width: 92, alignment: .trailing)
            Text(v).foregroundStyle(.white)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
    }
}
