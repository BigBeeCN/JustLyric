import SwiftUI
import LyricsKit
import LyricsUI

/// Playground clock: play/pause/scrub/0.5–2× speed. Position in ms.
@Observable
final class PlaygroundClock {
    var positionMs = 0.0
    var playing = false
    var speed = 1.0
    private var anchorPos = 0.0
    private var anchorHost = CFAbsoluteTimeGetCurrent()

    func probe() -> Double {
        playing
            ? anchorPos + (CFAbsoluteTimeGetCurrent() - anchorHost) * 1000 * speed
            : positionMs
    }
    func play() {
        anchorPos = positionMs
        anchorHost = CFAbsoluteTimeGetCurrent()
        playing = true
    }
    func pause() { positionMs = probe(); playing = false }
    func seek(_ ms: Double) {
        positionMs = ms
        anchorPos = ms
        anchorHost = CFAbsoluteTimeGetCurrent()
    }
}

/// ⌘⇧P window: fixture picker + live LyricsScrollView driven by the fake
/// clock, transport controls on the left column's footer and the style
/// panel + frame stats on the right.
struct PlaygroundView: View {
    @Environment(KaraokeStyleStore.self) private var styleStore
    @State private var fixture: PlaygroundFixture = .enWordLevel
    @State private var clock = PlaygroundClock()
    @State private var stats = FrameStats()
    @State private var doc = PlaygroundFixture.enWordLevel.doc()
    @State private var statsText = ""

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Picker("Fixture", selection: $fixture) {
                        ForEach(PlaygroundFixture.allCases, id: \.self) {
                            Text($0.title).tag($0)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 240)
                    Spacer()
                }
                .padding(10)
                Divider()
                LyricsScrollView(
                    lines: doc.lines,
                    positionMs: { clock.probe() },
                    style: styleStore.style, stats: stats)
                Divider()
                transport
            }
            .frame(maxWidth: .infinity)
            Divider()
            StylePanel(styleStore: styleStore, statsText: $statsText)
        }
        .background(Color(white: 0.07).ignoresSafeArea())
        .background(WindowResolver { $0?.tabbingMode = .disallowed })
        .preferredColorScheme(.dark)
        .onChange(of: fixture) { _, f in
            doc = f.doc()
            clock.pause()
            clock.seek(0)
        }
        .task { await statsLoop() }
    }

    private var transport: some View {
        HStack(spacing: 14) {
            Button(clock.playing ? "Pause" : "Play") {
                clock.playing ? clock.pause() : clock.play()
            }
            .keyboardShortcut(.space, modifiers: [])
            // Refresh at ~4 Hz so scrub position/time follow playback
            // (clock.probe() is pull-based; nothing else invalidates).
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                Slider(
                    value: Binding(
                        get: { clock.probe() },
                        set: { clock.seek($0) }),
                    in: 0...Double(doc.lines.last?.endMs ?? 30000))
            }
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                Text(timeString(clock.probe()))
                    .font(.system(.caption, design: .monospaced))
                    .frame(width: 64)
            }
            Text("speed")
                .font(.caption).foregroundStyle(.secondary)
            Slider(value: $clock.speed, in: 0.5...2.0)
                .frame(width: 90)
            Text(String(format: "%.2f×", clock.speed))
                .font(.system(.caption, design: .monospaced))
                .frame(width: 40)
        }
        .padding(10)
    }

    private func statsLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            stats.refresh(refreshHz: DisplayMetrics.refreshHz)
            statsText = String(format: "%.0fHz ", DisplayMetrics.refreshHz)
                + stats.hudLine
        }
    }

    private func timeString(_ ms: Double) -> String {
        let s = Int(ms) / 1000
        return String(format: "%d:%02d.%d", s / 60, s % 60, Int(ms) % 1000 / 100)
    }
}
