import SwiftUI
import LyricsKit

/// Apple-Music-style lyric list (P3a): left-aligned bold lines, the active
/// line anchored at `style.activeAnchor` of the viewport, spring cascade
/// (per-row delay), distance dim + blur, manual wheel scroll pausing
/// follow for `manualPauseSec` then springing back.
///
/// Only the active row (and the next row during its ~300 ms lead-in)
/// re-renders per frame — the TimelineView wraps just that row's Text.
public struct LyricsScrollView: View {
    public var lines: [LyricLine]
    /// Position probe (ms) — read once per frame for the live row.
    public var positionMs: () -> Double
    public var style: KaraokeStyle
    public var stats: FrameStats?

    @State private var driver = ScrollDriver()
    @State private var wheelMonitor: Any?

    public init(lines: [LyricLine], positionMs: @escaping () -> Double,
                style: KaraokeStyle, stats: FrameStats? = nil) {
        self.lines = lines
        self.positionMs = positionMs
        self.style = style
        self.stats = stats
    }

    public var body: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: style.lineSpacing) {
                ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                    row(i, line, viewportH: geo.size.height)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 56)
            .padding(.vertical, geo.size.height / 2)
            .task { await driveLoop() }
            .onAppear { startWheelMonitor(viewportH: geo.size.height) }
            .onDisappear { stopWheelMonitor() }
            .onChange(of: lines.map(\.startMs)) { _, _ in driver.reset() }
        }
        .clipped()
    }

    /// AM-style soft fade at the list's top/bottom edges (~40 pt) so
    /// lines leaving the lyric area fade out instead of being hard-cut
    /// at the header/footer boundary.
    private func fadeMask(height: CGFloat) -> LinearGradient {
        let f = min(0.5, max(0, 40 / max(1, height)))
        return LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .black, location: f),
            .init(color: .black, location: 1 - f),
            .init(color: .clear, location: 1)],
            startPoint: .top, endPoint: .bottom)
    }

    // MARK: - Rows

    @ViewBuilder
    private func row(_ i: Int, _ line: LyricLine,
                     viewportH: CGFloat) -> some View {
        if line.text.isEmpty {
            Color.clear.frame(height: 18)   // instrumental gap spacer
                .onGeometryChange(for: CGFloat.self) { $0.size.height }
                    action: { driver.heights.update(i, $0) }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                lyricText(i, line)
                if let tr = line.translation, !tr.isEmpty {
                    Text(tr)
                        .font(.system(size: style.fontSize
                                      * style.translationScale))
                        .foregroundStyle(.white.opacity(
                            i == driver.activeIndex
                                ? style.translationOpacity
                                : style.translationOpacity * 0.6))
                }
            }
            .blur(radius: blur(for: i))
            .opacity(opacity(for: i))
            .onGeometryChange(for: CGFloat.self) { $0.size.height }
                action: { driver.heights.update(i, $0) }
            .offset(y: driver.displayedShift(
                viewportH: viewportH, style: style))
            .animation(
                style.spring.delay(driver.cascadeDelay(for: i,
                                                       style: style)),
                value: driver.displayedShift(
                    viewportH: viewportH, style: style))
        }
    }

    @ViewBuilder
    private func lyricText(_ i: Int, _ line: LyricLine) -> some View {
        let font = Font.system(size: style.fontSize,
                               weight: style.weight)
        if i == driver.activeIndex || i == driver.leadInIndex {
            // Live row: per-frame fill. TimelineView wraps ONLY this Text.
            TimelineView(.animation) { _ in
                let _ = stats?.tick()
                karaokeText(line)
                    .font(font)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textRenderer(KaraokeRenderer(
                        positionMs: positionMs(), style: style,
                        stats: stats))
            }
        } else {
            let _ = stats?.noteRowEval()
            karaokeText(line)
                .font(font)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func blur(for i: Int) -> CGFloat {
        guard let a = driver.activeIndex else { return 0 }
        return style.distanceBlur(abs(i - a))
    }

    private func opacity(for i: Int) -> Double {
        i == driver.activeIndex ? 1 : style.inactiveOpacity
    }

    // MARK: - Driver loop + wheel

    /// 60 Hz index/lead-in/resume loop — cancelled by .task on disappear;
    /// all writes are change-guarded so the body isn't re-evaluated per frame.
    private func driveLoop() async {
        while !Task.isCancelled {
            driver.update(positionMs: positionMs(), lines: lines)
            driver.maybeResume(style: style)
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private func startWheelMonitor(viewportH: CGFloat) {
        wheelMonitor = NSEvent.addLocalMonitorForEvents(
            matching: .scrollWheel) { [driver] e in
                if e.window?.isKeyWindow == true {
                    driver.wheel(deltaY: e.scrollingDeltaY,
                                 viewportH: viewportH, style: style)
                }
                return e
            }
    }

    private func stopWheelMonitor() {
        if let m = wheelMonitor { NSEvent.removeMonitor(m) }
        wheelMonitor = nil
    }
}
